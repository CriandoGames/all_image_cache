import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:meta/meta.dart';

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
    StaleFallbackPolicy staleFallbackPolicy = defaultStaleFallbackPolicy,
    ImageCacheLogger logger = const NoopCacheLogger(),
    FutureOr<void> Function()? onDispose,
  })  : _l1 = l1,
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
        _negativeCacheStatusCodes = Set<int>.unmodifiable(
          negativeCacheStatusCodes,
        ),
        _staleFallbackPolicy = staleFallbackPolicy,
        _logger = logger,
        _onDispose = onDispose;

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
  final StaleFallbackPolicy _staleFallbackPolicy;
  final ImageCacheLogger _logger;
  final FutureOr<void> Function()? _onDispose;

  /// In-flight fetches by cache key.
  ///
  /// PT-BR: fetches em andamento, por chave; evita que duas chamadas
  /// simultaneas para a mesma fonte disparem dois downloads.
  final Map<String, _InFlightEntry> _inFlight = <String, _InFlightEntry>{};
  final Map<String, _NegativeCacheEntry> _negativeCache =
      <String, _NegativeCacheEntry>{};
  final Map<String, int> _keyGenerations = <String, int>{};
  final Map<String, int> _activeOperations = <String, int>{};
  final Map<String, Future<void>> _keyMutations = <String, Future<void>>{};
  final LinkedHashMap<_ProviderCacheIdentity, _ProviderCacheRecord>
      _providerCacheRecords =
      LinkedHashMap<_ProviderCacheIdentity, _ProviderCacheRecord>();

  static const int _maxProviderCacheRecords = 1000;
  int _cacheGeneration = 0;
  bool _disposed = false;
  Future<void>? _disposeFuture;
  Completer<void>? _clearCompleter;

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
    _ensureNotDisposed();
    final clearBarrier = _clearCompleter?.future;
    if (clearBarrier != null) {
      return clearBarrier.then(
        (_) => getBytes(source, ttl: ttl, onProgress: onProgress),
      );
    }
    final key = _keyGenerator.generate(source);

    final negativeHit = _negativeCache[key];
    if (negativeHit != null) {
      if (negativeHit.expiresAt.isAfter(DateTime.now())) {
        _logger.log(CacheEvent(CacheEventType.negativeCacheHit, key: key));
        return Future<Uint8List>.error(negativeHit.error);
      }
      _negativeCache.remove(key);
    }

    final generation = _generationFor(key);
    final existing = _inFlight[key];
    if (existing != null && existing.generation == generation) {
      return existing.future;
    }

    late final _InFlightEntry entry;
    _activeOperations[key] = (_activeOperations[key] ?? 0) + 1;
    final future =
        _resolve(key, source, ttl, onProgress, generation).whenComplete(() {
      if (identical(_inFlight[key], entry)) {
        _inFlight.remove(key);
      }
      _finishOperation(key);
    });
    entry = _InFlightEntry(future, generation);
    _inFlight[key] = entry;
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
    _CacheGeneration generation,
  ) async {
    final effectiveTtl = _ttlFor(source, ttl);
    final memoryHit = await _l1.read(key);
    if (memoryHit != null && _isUsableHit(memoryHit, effectiveTtl)) {
      await _adoptTtlIfNeeded(key, memoryHit, effectiveTtl, generation);
      _recordProviderExpiry(
        key,
        effectiveTtl,
        _expiresAtFor(memoryHit, effectiveTtl),
      );
      _logger.log(CacheEvent(CacheEventType.hitMemory, key: key));
      return _readOnly(memoryHit.bytes);
    }

    final diskHit = await _l2.read(key);
    if (diskHit != null && _isUsableHit(diskHit, effectiveTtl)) {
      _logger.log(CacheEvent(CacheEventType.hitDisk, key: key));
      final expiresAt = _expiresAtFor(diskHit, effectiveTtl);
      await _withKeyMutation(key, () async {
        if (!_isCurrent(key, generation)) return;
        await _l2.touch(key);
        if (diskHit.meta.expiresAt == null && expiresAt != null) {
          await _l2.write(key, diskHit.bytes, expiresAt: expiresAt);
        }
      });
      // Repopula L1 pra próxima leitura não precisar tocar disco de novo.
      await _withKeyMutation(key, () async {
        if (!_isCurrent(key, generation)) return;
        await _l1.write(
          key,
          diskHit.bytes,
          expiresAt: expiresAt,
          etag: diskHit.meta.etag,
        );
      });
      _recordProviderExpiry(key, effectiveTtl, expiresAt);
      return _readOnly(diskHit.bytes);
    }

    _logger.log(CacheEvent(CacheEventType.miss, key: key));
    try {
      return await _fetchCompressAndStore(
        key,
        source,
        effectiveTtl,
        onProgress,
        generation,
      );
    } catch (error) {
      final staleHit = diskHit ?? memoryHit;
      if (staleHit == null || !_staleFallbackPolicy(source, error)) rethrow;
      _recordProviderExpiry(key, effectiveTtl, DateTime.now());
      _logger.log(
        CacheEvent(
          CacheEventType.hitStale,
          key: key,
          data: {'reason': error.runtimeType.toString()},
        ),
      );
      return _readOnly(staleHit.bytes);
    }
  }

  Future<Uint8List> _fetchCompressAndStore(
    String key,
    ImageSource source,
    Duration? ttl,
    FetchProgressCallback? onProgress,
    _CacheGeneration generation,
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
      if (_isCurrent(key, generation)) {
        _cacheNegativeErrorIfNeeded(key, error);
      }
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
    final storedBytes = await _withKeyMutation(key, () async {
      if (!_isCurrent(key, generation)) return null;
      final cacheBytes = Uint8List.fromList(finalBytes);
      await _l2.write(key, cacheBytes, expiresAt: expiresAt);
      await _l1.write(key, cacheBytes, expiresAt: expiresAt);
      return cacheBytes;
    });
    if (storedBytes == null) return _readOnly(finalBytes);
    _recordProviderExpiry(key, ttl, expiresAt);
    _logger.log(
      CacheEvent(
        CacheEventType.stored,
        key: key,
        data: {'bytes': finalBytes.length},
      ),
    );

    await _runCleanup();
    return _readOnly(storedBytes);
  }

  /// Insere bytes diretamente no cache, sem passar por fetch — útil pra
  /// "primar" o cache com algo que o app já tem em mãos (ex: resposta de
  /// upload que o app quer exibir sem re-buscar da rede).
  /// This is a stable advanced API for callers that deliberately own the
  /// opaque logical key schema. To make the entry reachable through
  /// [getBytes], [key] must equal the configured [CacheKeyGenerator] output for
  /// that source. Applications should normally prefer [putSourceBytes].
  Future<void> putBytes(
    String key,
    Uint8List bytes, {
    DateTime? expiresAt,
  }) async {
    final clearBarrier = _clearCompleter?.future;
    if (clearBarrier != null) await clearBarrier;
    _ensureNotDisposed();
    _invalidateKey(key);
    final generation = _generationFor(key);
    _activeOperations[key] = (_activeOperations[key] ?? 0) + 1;
    try {
      final finalBytes = _looksLikeSvg(bytes)
          ? bytes
          : await _compressor.compress(bytes, _compressOptions);
      final stored = await _withKeyMutation(key, () async {
        if (!_isCurrent(key, generation)) return false;
        final cacheBytes = Uint8List.fromList(finalBytes);
        await _l2.write(key, cacheBytes, expiresAt: expiresAt);
        await _l1.write(key, cacheBytes, expiresAt: expiresAt);
        return true;
      });
      if (!stored) return;
      _logger.log(
        CacheEvent(
          CacheEventType.stored,
          key: key,
          data: {'bytes': finalBytes.length},
        ),
      );
      await _runCleanup();
    } finally {
      _finishOperation(key);
    }
  }

  /// Stores bytes for [source] without exposing cache-key generation to the
  /// caller. It has the same authoritative invalidation semantics as
  /// [putBytes].
  Future<void> putSourceBytes(
    ImageSource source,
    Uint8List bytes, {
    DateTime? expiresAt,
  }) {
    return putBytes(
      _keyGenerator.generate(source),
      bytes,
      expiresAt: expiresAt,
    );
  }

  /// Evicts an opaque logical cache [key].
  ///
  /// This is the raw-key counterpart of [putBytes]. Applications should
  /// normally prefer [evictSource].
  Future<void> evict(String key) async {
    final clearBarrier = _clearCompleter?.future;
    if (clearBarrier != null) await clearBarrier;
    _ensureNotDisposed();
    _invalidateKey(key);
    await _withKeyMutation(key, () async {
      await _l1.delete(key);
      await _l2.delete(key);
    });
    if (!_activeOperations.containsKey(key)) {
      _keyGenerations.remove(key);
    }
    _logger.log(CacheEvent(CacheEventType.evicted, key: key));
  }

  /// Invalidates [source] without requiring callers to know cache-key details.
  Future<void> evictSource(ImageSource source) {
    return evict(_keyGenerator.generate(source));
  }

  /// Invalidates [source], fetches it again, and stores the fresh result.
  ///
  /// Any request for the same source that started before this call may still
  /// receive its own bytes, but cannot overwrite the refreshed cache entry.
  Future<Uint8List> refresh(
    ImageSource source, {
    Duration? ttl,
    FetchProgressCallback? onProgress,
  }) async {
    await evictSource(source);
    return getBytes(source, ttl: ttl, onProgress: onProgress);
  }

  Future<void> clear() {
    _ensureNotDisposed();
    final activeClear = _clearCompleter;
    if (activeClear != null) return activeClear.future;

    final completer = Completer<void>();
    _clearCompleter = completer;
    () async {
      try {
        _cacheGeneration++;
        _keyGenerations.clear();
        _inFlight.clear();
        _negativeCache.clear();
        _providerCacheRecords.clear();
        final pendingMutations = _keyMutations.values.toList(growable: false);
        await Future.wait(pendingMutations);
        await _l1.clear();
        await _l2.clear();
        _logger.log(const CacheEvent(CacheEventType.cleared, key: '*'));
        completer.complete();
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      } finally {
        if (identical(_clearCompleter, completer)) {
          _clearCompleter = null;
        }
      }
    }();
    return completer.future;
  }

  /// Returns statistics for L2 only.
  ///
  /// L2 is the persistent disk-backed layer on native platforms and the
  /// process-local secondary layer on Web. L1 memory usage is not included.
  Future<CacheStoreStats> l2Stats() {
    _ensureNotDisposed();
    return _l2.stats();
  }

  /// Backwards-compatible alias for [l2Stats].
  ///
  /// This method reports L2 only and is retained for the complete 1.x line.
  @Deprecated('Use l2Stats(); stats() reports only the L2 cache layer.')
  Future<CacheStoreStats> stats() => l2Stats();

  /// Releases resources owned by this manager without deleting persistent
  /// cache entries.
  ///
  /// Work started before disposal may still complete for its original caller,
  /// but it loses authority to write to L1/L2. Further public operations throw
  /// [StateError]. The method is idempotent.
  Future<void> dispose() {
    final existing = _disposeFuture;
    if (existing != null) return existing;

    _disposed = true;
    _cacheGeneration++;
    _keyGenerations.clear();
    _inFlight.clear();
    _negativeCache.clear();
    _providerCacheRecords.clear();

    late final Future<void> future;
    future = () async {
      final clearBarrier = _clearCompleter?.future;
      if (clearBarrier != null) {
        try {
          await clearBarrier;
        } on Object {
          // Disposal must still release owned resources after clear failure.
        }
      }
      final pendingMutations = _keyMutations.values.toList(growable: false);
      await Future.wait(pendingMutations);
      await _onDispose?.call();
    }();
    _disposeFuture = future;
    return future;
  }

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
        await evict(key);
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
    _CacheGeneration generation,
  ) async {
    final expiresAt = _expiresAtFor(hit, ttl);
    if (hit.meta.expiresAt != null || expiresAt == null) return;
    await _withKeyMutation(key, () async {
      if (!_isCurrent(key, generation)) return;
      await _l1.write(key, hit.bytes, expiresAt: expiresAt);
      await _l2.write(key, hit.bytes, expiresAt: expiresAt);
    });
  }

  _CacheGeneration _generationFor(String key) {
    return _CacheGeneration(_cacheGeneration, _keyGenerations[key] ?? 0);
  }

  bool _isCurrent(String key, _CacheGeneration generation) {
    return generation == _generationFor(key);
  }

  void _invalidateKey(String key) {
    _keyGenerations[key] = (_keyGenerations[key] ?? 0) + 1;
    _inFlight.remove(key);
    _negativeCache.remove(key);
    _providerCacheRecords.removeWhere((identity, _) => identity.key == key);
  }

  void _finishOperation(String key) {
    final remaining = (_activeOperations[key] ?? 1) - 1;
    if (remaining > 0) {
      _activeOperations[key] = remaining;
      return;
    }
    _activeOperations.remove(key);
    _keyGenerations.remove(key);
  }

  Future<T> _withKeyMutation<T>(String key, Future<T> Function() action) async {
    final previous = _keyMutations[key] ?? Future<void>.value();
    final completed = Completer<void>();
    _keyMutations[key] = completed.future;
    try {
      await previous;
      return await action();
    } finally {
      completed.complete();
      if (identical(_keyMutations[key], completed.future)) {
        _keyMutations.remove(key);
      }
    }
  }

  void _recordProviderExpiry(String key, Duration? ttl, DateTime? expiresAt) {
    final identity = _ProviderCacheIdentity(key, ttl);
    final record = _providerCacheRecords.remove(identity);
    if (record == null) return;
    record.expiresAt = expiresAt;
    _providerCacheRecords[identity] = record;
  }

  void _ensureNotDisposed() {
    if (_disposed) {
      throw StateError('ImageCacheManager has been disposed.');
    }
  }
}

/// Presentation-only operations deliberately excluded from the public barrel.
@internal
extension ImageCacheManagerPresentationInternals on ImageCacheManager {
  /// Returns the identity token used by the Flutter provider cache.
  Object obtainProviderCacheToken(ImageSource source, {Duration? ttl}) {
    _ensureNotDisposed();
    final key = _keyGenerator.generate(source);
    final effectiveTtl = _ttlFor(source, ttl);
    if (effectiveTtl != null && effectiveTtl <= Duration.zero) {
      return Object();
    }

    final identity = _ProviderCacheIdentity(key, effectiveTtl);
    var record = _providerCacheRecords.remove(identity);
    if (record != null &&
        record.expiresAt != null &&
        !record.expiresAt!.isAfter(DateTime.now())) {
      record = null;
    }
    record ??= _ProviderCacheRecord(Object());
    _providerCacheRecords[identity] = record;
    while (_providerCacheRecords.length >
        ImageCacheManager._maxProviderCacheRecords) {
      _providerCacheRecords.remove(_providerCacheRecords.keys.first);
    }
    return record.token;
  }

  /// Evicts [source] only while its cached content still matches [failedBytes].
  ///
  /// A newer `putSourceBytes` or `refresh` queued before this check changes the
  /// cached content, so the stale failure loses authority to evict it.
  Future<bool> evictSourceIfCurrent(
    ImageSource source, {
    required Uint8List failedBytes,
  }) {
    _ensureNotDisposed();
    final key = _keyGenerator.generate(source);
    return _withKeyMutation(key, () async {
      final memoryHit = await _l1.read(key);
      final diskHit = await _l2.read(key);
      if (memoryHit == null && diskHit == null) return false;
      if (memoryHit != null && !_sameBytes(memoryHit.bytes, failedBytes)) {
        return false;
      }
      if (diskHit != null && !_sameBytes(diskHit.bytes, failedBytes)) {
        return false;
      }

      _invalidateKey(key);
      await _l1.delete(key);
      await _l2.delete(key);
      if (!_activeOperations.containsKey(key)) {
        _keyGenerations.remove(key);
      }
      _logger.log(CacheEvent(CacheEventType.evicted, key: key));
      return true;
    });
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

class _InFlightEntry {
  const _InFlightEntry(this.future, this.generation);

  final Future<Uint8List> future;
  final _CacheGeneration generation;
}

class _CacheGeneration {
  const _CacheGeneration(this.global, this.key);

  final int global;
  final int key;

  @override
  bool operator ==(Object other) =>
      other is _CacheGeneration && other.global == global && other.key == key;

  @override
  int get hashCode => Object.hash(global, key);
}

class _ProviderCacheIdentity {
  const _ProviderCacheIdentity(this.key, this.ttl);

  final String key;
  final Duration? ttl;

  @override
  bool operator ==(Object other) =>
      other is _ProviderCacheIdentity && other.key == key && other.ttl == ttl;

  @override
  int get hashCode => Object.hash(key, ttl);
}

class _ProviderCacheRecord {
  _ProviderCacheRecord(this.token);

  final Object token;
  DateTime? expiresAt;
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

Uint8List _readOnly(Uint8List bytes) => bytes.asUnmodifiableView();

bool _sameBytes(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var index = 0; index < a.length; index++) {
    if (a[index] != b[index]) return false;
  }
  return true;
}
