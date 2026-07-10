import 'dart:convert';
import 'dart:typed_data';

import '../domain/domain.dart';

/// Central cache engine.
///
/// It orchestrates L1 memory cache, L2 persistent cache, fetchers, optional
/// compression, cleanup, stale fallback, and negative caching.
///
/// The engine depends only on contracts injected in the constructor. It does
/// not import Flutter, `all_box`, or `all_image_compress` directly, which keeps
/// the cache flow testable with fakes.
///
/// PT-BR: Orquestrador central da lib: L1 (memória) → L2 (disco) → fetch →
/// compressão → grava. É a única classe que conhece todas as camadas ao
/// mesmo tempo; tudo abaixo dela (data/*) só conhece os contratos de
/// `domain`, e tudo acima (presentation/*) só conhece esta classe.
///
/// Não conhece Flutter, `all_box` nem `all_image_compress` diretamente —
/// só os contratos injetados no construtor. Isso é o que permite testar a
/// engine inteira com fakes, sem nenhuma dependência real montada.
class ImageCacheManager {
  /// Creates a cache manager from explicit storage, fetching, key generation,
  /// compression, cleanup, and logging dependencies.
  ImageCacheManager({
    required ImageCacheStore l1,
    required ImageCacheStore l2,
    required List<ImageFetcher> fetchers,
    required CacheKeyGenerator keyGenerator,
    ImageCompressor compressor = const NoopImageCompressor(),
    ImageCompressOptions compressOptions = const ImageCompressOptions(),
    CleanupStrategy cleanupStrategy = const NoCleanupStrategy(),
    int? maxEntries,
    int? maxSizeBytes,
    Duration? defaultTtl,
    CacheTtlResolver? ttlResolver,
    Duration? negativeCacheDuration,
    Set<int> negativeCacheStatusCodes = const {404},
    ImageCacheLogger logger = const NoopCacheLogger(),
  }) : _l1 = l1,
       _l2 = l2,
       _fetchers = fetchers,
       _keyGenerator = keyGenerator,
       _compressor = compressor,
       _compressOptions = compressOptions,
       _cleanupStrategy = cleanupStrategy,
       _maxEntries = maxEntries,
       _maxSizeBytes = maxSizeBytes,
       _defaultTtl = defaultTtl,
       _ttlResolver = ttlResolver,
       _negativeCacheDuration = negativeCacheDuration,
       _negativeCacheStatusCodes = negativeCacheStatusCodes,
       _logger = logger;

  final ImageCacheStore _l1;
  final ImageCacheStore _l2;
  final List<ImageFetcher> _fetchers;
  final CacheKeyGenerator _keyGenerator;
  final ImageCompressor _compressor;
  final ImageCompressOptions _compressOptions;
  final CleanupStrategy _cleanupStrategy;
  final int? _maxEntries;
  final int? _maxSizeBytes;
  final Duration? _defaultTtl;
  final CacheTtlResolver? _ttlResolver;
  final Duration? _negativeCacheDuration;
  final Set<int> _negativeCacheStatusCodes;
  final ImageCacheLogger _logger;

  /// In-flight fetches by cache key.
  ///
  /// PT-BR: fetches em andamento, por chave; evita que duas chamadas
  /// simultaneas para a mesma fonte disparem dois downloads.
  final Map<String, Future<Uint8List>> _inFlight =
      <String, Future<Uint8List>>{};
  final Map<String, _NegativeCacheEntry> _negativeCache =
      <String, _NegativeCacheEntry>{};

  /// Resolves bytes for [source].
  ///
  /// The lookup order is L1 memory, L2 disk, then the first matching
  /// [ImageFetcher]. Only valid, non-expired hits are returned directly.
  ///
  /// PT-BR: busca os bytes de [source]: memoria, disco e fetcher, nessa ordem,
  /// parando no primeiro hit valido.
  Future<Uint8List> getBytes(
    ImageSource source, {
    Duration? ttl,
    FetchProgressCallback? onProgress,
  }) {
    final key = _keyGenerator.generate(source);

    final negativeHit = _negativeCache[key];
    if (negativeHit != null) {
      if (negativeHit.expiresAt.isAfter(DateTime.now())) {
        _logger.log(CacheEvent(CacheEventType.negativeCacheHit, key: key));
        return Future<Uint8List>.error(negativeHit.error);
      }
      _negativeCache.remove(key);
    }

    final existing = _inFlight[key];
    if (existing != null) return existing;

    final future = _resolve(key, source, ttl, onProgress).whenComplete(() {
      _inFlight.remove(key);
    });
    _inFlight[key] = future;
    return future;
  }

  /// Loads [source] into cache without requiring callers to use returned bytes.
  ///
  /// Equivalent to awaiting [getBytes], but makes pre-caching intent explicit.
  ///
  /// PT-BR: carrega e grava [source] no cache sem obrigar o chamador a usar os
  /// bytes retornados.
  Future<void> precache(
    ImageSource source, {
    Duration? ttl,
    FetchProgressCallback? onProgress,
  }) async {
    await getBytes(source, ttl: ttl, onProgress: onProgress);
  }

  Future<Uint8List> _resolve(
    String key,
    ImageSource source,
    Duration? ttl,
    FetchProgressCallback? onProgress,
  ) async {
    final effectiveTtl = _ttlFor(source, ttl);
    final memoryHit = await _l1.read(key);
    if (memoryHit != null && _isUsableHit(memoryHit, effectiveTtl)) {
      await _adoptTtlIfNeeded(key, memoryHit, effectiveTtl);
      _logger.log(CacheEvent(CacheEventType.hitMemory, key: key));
      return memoryHit.bytes;
    }

    final diskHit = await _l2.read(key);
    if (diskHit != null && _isUsableHit(diskHit, effectiveTtl)) {
      _logger.log(CacheEvent(CacheEventType.hitDisk, key: key));
      final expiresAt = _expiresAtFor(diskHit, effectiveTtl);
      await _l2.touch(key);
      if (diskHit.meta.expiresAt == null && expiresAt != null) {
        await _l2.write(key, diskHit.bytes, expiresAt: expiresAt);
      }
      // Repopula L1 pra próxima leitura não precisar tocar disco de novo.
      await _l1.write(
        key,
        diskHit.bytes,
        expiresAt: expiresAt,
        etag: diskHit.meta.etag,
      );
      return diskHit.bytes;
    }

    _logger.log(CacheEvent(CacheEventType.miss, key: key));
    try {
      return await _fetchCompressAndStore(
        key,
        source,
        effectiveTtl,
        onProgress,
      );
    } catch (_) {
      final staleHit = diskHit ?? memoryHit;
      if (staleHit == null) rethrow;
      _logger.log(CacheEvent(CacheEventType.hitStale, key: key));
      return staleHit.bytes;
    }
  }

  Future<Uint8List> _fetchCompressAndStore(
    String key,
    ImageSource source,
    Duration? ttl,
    FetchProgressCallback? onProgress,
  ) async {
    final fetcher = _fetchers.where((f) => f.canFetch(source)).firstOrNull;
    if (fetcher == null) {
      throw StateError(
        'Nenhum ImageFetcher registrado sabe buscar ${source.runtimeType}. '
        'Verifique a configuração da lib (fetchers).',
      );
    }

    _logger.log(CacheEvent(CacheEventType.fetchStart, key: key));
    final Uint8List rawBytes;
    try {
      rawBytes = await fetcher.fetch(source, onProgress: onProgress);
    } catch (error) {
      _logger.log(
        CacheEvent(CacheEventType.fetchError, key: key, error: error),
      );
      _cacheNegativeErrorIfNeeded(key, error);
      rethrow;
    }
    _logger.log(
      CacheEvent(
        CacheEventType.fetchSuccess,
        key: key,
        data: {'bytes': rawBytes.length},
      ),
    );

    final finalBytes = _looksLikeSvg(rawBytes)
        ? rawBytes
        : await _compressor.compress(rawBytes, _compressOptions);
    if (finalBytes.length != rawBytes.length) {
      _logger.log(
        CacheEvent(
          CacheEventType.compressed,
          key: key,
          data: {
            'originalBytes': rawBytes.length,
            'compressedBytes': finalBytes.length,
          },
        ),
      );
    }

    final expiresAt = ttl == null ? null : DateTime.now().add(ttl);
    await _l2.write(key, finalBytes, expiresAt: expiresAt);
    await _l1.write(key, finalBytes, expiresAt: expiresAt);
    _logger.log(
      CacheEvent(
        CacheEventType.stored,
        key: key,
        data: {'bytes': finalBytes.length},
      ),
    );

    await _runCleanup();
    return finalBytes;
  }

  /// Insere bytes diretamente no cache, sem passar por fetch — útil pra
  /// "primar" o cache com algo que o app já tem em mãos (ex: resposta de
  /// upload que o app quer exibir sem re-buscar da rede).
  Future<void> putBytes(
    String key,
    Uint8List bytes, {
    DateTime? expiresAt,
  }) async {
    final finalBytes = _looksLikeSvg(bytes)
        ? bytes
        : await _compressor.compress(bytes, _compressOptions);
    await _l2.write(key, finalBytes, expiresAt: expiresAt);
    await _l1.write(key, finalBytes, expiresAt: expiresAt);
    _logger.log(
      CacheEvent(
        CacheEventType.stored,
        key: key,
        data: {'bytes': finalBytes.length},
      ),
    );
    await _runCleanup();
  }

  Future<void> evict(String key) async {
    await _l1.delete(key);
    await _l2.delete(key);
    _logger.log(CacheEvent(CacheEventType.evicted, key: key));
  }

  Future<void> clear() async {
    await _l1.clear();
    await _l2.clear();
    _logger.log(const CacheEvent(CacheEventType.cleared, key: '*'));
  }

  Future<CacheStoreStats> stats() => _l2.stats();

  Future<void> _runCleanup() async {
    if (_maxEntries == null && _maxSizeBytes == null) return;
    try {
      final entries = await _l2.entries();
      final toEvict = _cleanupStrategy.selectForEviction(
        entries: entries,
        maxEntries: _maxEntries,
        maxSizeBytes: _maxSizeBytes,
      );
      for (final key in toEvict) {
        await _l1.delete(key);
        await _l2.delete(key);
        _logger.log(CacheEvent(CacheEventType.evicted, key: key));
      }
    } catch (_) {
      // Falha de limpeza não deve derrubar o fluxo normal de cache — a
      // próxima escrita tenta de novo.
    }
  }

  void _cacheNegativeErrorIfNeeded(String key, Object error) {
    final duration = _negativeCacheDuration;
    if (duration == null ||
        error is! ImageHttpException ||
        !_negativeCacheStatusCodes.contains(error.statusCode)) {
      return;
    }

    _negativeCache[key] = _NegativeCacheEntry(
      error,
      DateTime.now().add(duration),
    );
    _logger.log(
      CacheEvent(
        CacheEventType.negativeCached,
        key: key,
        error: error,
        data: {'statusCode': error.statusCode},
      ),
    );
  }

  Duration? _ttlFor(ImageSource source, Duration? ttl) {
    return ttl ?? _ttlResolver?.call(source) ?? _defaultTtl;
  }

  bool _isUsableHit(CachedImageData hit, Duration? ttl) {
    if (ttl != null && ttl <= Duration.zero) return false;
    if (hit.meta.isExpired) return false;
    if (hit.meta.expiresAt != null || ttl == null) return true;
    return true;
  }

  DateTime? _expiresAtFor(CachedImageData hit, Duration? ttl) {
    if (hit.meta.expiresAt != null) return hit.meta.expiresAt;
    if (ttl == null) return null;
    return DateTime.now().add(ttl);
  }

  Future<void> _adoptTtlIfNeeded(
    String key,
    CachedImageData hit,
    Duration? ttl,
  ) async {
    final expiresAt = _expiresAtFor(hit, ttl);
    if (hit.meta.expiresAt != null || expiresAt == null) return;
    await _l1.write(key, hit.bytes, expiresAt: expiresAt);
    await _l2.write(key, hit.bytes, expiresAt: expiresAt);
  }
}

extension _IterableFirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

class _NegativeCacheEntry {
  const _NegativeCacheEntry(this.error, this.expiresAt);

  final Object error;
  final DateTime expiresAt;
}

bool _looksLikeSvg(Uint8List bytes) {
  if (bytes.isEmpty) return false;

  final sampleLength = bytes.length < 512 ? bytes.length : 512;
  final sample = utf8.decode(
    bytes.sublist(0, sampleLength),
    allowMalformed: true,
  );
  final normalized = sample.trimLeft().toLowerCase();

  return normalized.startsWith('<svg') ||
      (normalized.startsWith('<?xml') && normalized.contains('<svg'));
}
