import 'package:all_box/all_box.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../data/data.dart';
import '../domain/domain.dart';
import '../engine/image_cache_manager.dart';

/// Main public entry point for configuring and accessing the cache engine.
///
/// Call [init] during app startup, then use [instance] anywhere. Calling
/// [init] again disposes the previous manager before opening the replacement.
///
/// PT-BR: ponto unico de entrada publico para configurar e acessar a engine
/// de cache.
class AllImageCache {
  AllImageCache._();

  static ImageCacheManager? _instance;
  static bool _isInitializing = false;

  /// Engine configured by [init].
  ///
  /// Throws [StateError] when accessed before initialization.
  ///
  /// PT-BR: engine configurada por [init]. Lanca [StateError] antes da
  /// inicializacao.
  static ImageCacheManager get instance {
    final manager = _instance;
    if (manager == null) {
      throw StateError(
        'AllImageCache.init() precisa ser chamado (e aguardado) antes de '
        'usar AllImageCache.instance — normalmente no main(), depois de '
        'WidgetsFlutterBinding.ensureInitialized().',
      );
    }
    return manager;
  }

  /// Whether [init] completed successfully.
  ///
  /// PT-BR: `true` depois que [init] completa com sucesso.
  static bool get isInitialized => _instance != null;

  /// Builds the production cache engine and stores it in [instance].
  ///
  /// A completed previous manager is disposed before reinitialization. Two
  /// concurrent initialization calls are rejected with [StateError].
  /// Package-owned lifecycle failures use [StateError]; setup errors from
  /// injected or platform dependencies propagate unchanged.
  ///
  /// PT-BR: monta a engine de producao e armazena em [instance]. Todas as
  /// dependencias podem ser trocadas por contratos publicos.
  static Future<ImageCacheManager> init({
    /// Optional directory used by the disk cache outside web.
    ///
    /// PT-BR: diretorio opcional usado pelo cache em disco fora do web.
    String? cacheDirectoryPath,
    String containerName = 'all_image_cache',

    /// Applies strict `all_box 1.x` portable container-name validation.
    ///
    /// This option and its `true` default are stable for the 1.x line.
    bool validateContainerName = true,

    /// Maximum number of entries kept in L2. `null` means unlimited.
    ///
    /// PT-BR: limite de entradas em L2. `null` significa sem limite.
    int? maxEntries = 200,

    /// Maximum total L2 size in bytes. `null` means unlimited.
    ///
    /// PT-BR: limite total em bytes no L2. `null` significa sem limite.
    int? maxSizeBytes,
    CleanupStrategy cleanupStrategy = const LruCleanupStrategy(),

    /// Default positive-cache TTL. `null` preserves the current behavior:
    /// images do not expire by time unless a per-call TTL or [ttlResolver]
    /// provides one.
    ///
    /// PT-BR: TTL padrao para cache positivo. `null` mantem o comportamento
    /// atual: imagens nao expiram por tempo, exceto quando a chamada ou o
    /// [ttlResolver] informar um TTL.
    Duration? defaultTtl,

    /// Optional source-based TTL policy. It is used when a call does not pass a
    /// TTL explicitly. Returning `null` falls back to [defaultTtl].
    ///
    /// PT-BR: politica opcional de TTL por fonte. E usada quando a chamada nao
    /// informa TTL explicitamente. Retornar `null` usa [defaultTtl].
    CacheTtlResolver? ttlResolver,

    /// Maximum entries kept in the in-memory L1 cache.
    ///
    /// PT-BR: quantidade maxima de entradas no cache L1 em memoria.
    int memoryCacheMaxEntries = 100,

    /// Maximum total L1 size in bytes. `null` means unlimited.
    ///
    /// PT-BR: limite total em bytes no cache L1. `null` significa sem limite.
    int? memoryCacheMaxSizeBytes,

    /// Duration for opt-in negative caching of configured HTTP status codes.
    ///
    /// PT-BR: duracao do cache negativo opt-in para status HTTP configurados.
    Duration? negativeCacheDuration,
    Set<int> negativeCacheStatusCodes = const {404},

    /// Decides which refresh errors may return expired bytes.
    ///
    /// The default permits transport failures, configured network timeouts,
    /// and HTTP 5xx. It rejects 401/403/404, compression errors, storage
    /// failures, and programming errors.
    StaleFallbackPolicy staleFallbackPolicy = defaultStaleFallbackPolicy,

    /// Optional timeout for sending a network request and stream inactivity.
    Duration? networkTimeout,

    /// Optional maximum number of bytes accepted from a network response.
    int? maxDownloadBytes,

    /// Enables optional compression before storing bytes.
    ///
    /// Ignored when [compressor] is provided directly.
    ///
    /// PT-BR: habilita compressao opcional antes de gravar bytes. Ignorado se
    /// [compressor] for informado.
    bool enableCompression = false,
    ImageCompressOptions compressOptions = const ImageCompressOptions(),

    /// Custom compressor. Overrides [enableCompression].
    ///
    /// PT-BR: compressor customizado; sobrepoe [enableCompression].
    ImageCompressor? compressor,
    CacheKeyGenerator? keyGenerator,
    ImageCacheLogger logger = const NoopCacheLogger(),

    /// Additional fetchers checked after the built-in network, file, and bytes
    /// fetchers.
    ///
    /// PT-BR: fetchers adicionais verificados depois dos fetchers nativos.
    List<ImageFetcher> extraFetchers = const [],
  }) async {
    if (_isInitializing) {
      throw StateError('AllImageCache.init() is already in progress.');
    }
    _isInitializing = true;

    AllBox? metadataBox;
    NativeNetworkFetcher? networkFetcher;
    try {
      final previous = _instance;
      _instance = null;
      if (previous != null) {
        await previous.dispose();
      }

      final ImageCacheStore l2;
      if (kIsWeb) {
        l2 = AllBoxImageCacheStore(
          metadata: InMemoryBoxPort<Map<String, dynamic>>(),
          bytesStorage: InMemoryBytesStorage(),
        );
      } else {
        final resolvedPath =
            cacheDirectoryPath ?? (await getApplicationCacheDirectory()).path;

        metadataBox = await AllBox.init(
          containerName,
          path: resolvedPath,
          validateContainerName: validateContainerName,
          onPersistenceError: (error) {
            logger.log(
              CacheEvent(
                CacheEventType.persistenceError,
                key: '*',
                error: error,
                data: {
                  'operation': error.operation,
                  'hasUnpersistedChanges': error.hasUnpersistedChanges,
                },
              ),
            );
          },
        );
        final bytesStorage = FileBytesStorage(
          blobDirectoryFor(resolvedPath, containerName),
        );
        await bytesStorage.recover();

        l2 = AllBoxImageCacheStore(
          metadata: AllBoxMetadataPort(metadataBox),
          bytesStorage: bytesStorage,
        );
      }
      final l1 = LruMemoryStore(
        maxEntries: memoryCacheMaxEntries,
        maxSizeBytes: memoryCacheMaxSizeBytes,
      );

      final createdNetworkFetcher = NativeNetworkFetcher(
        timeout: networkTimeout,
        maxDownloadBytes: maxDownloadBytes,
      );
      networkFetcher = createdNetworkFetcher;
      final fetchers = <ImageFetcher>[
        createdNetworkFetcher,
        const NativeFileFetcher(),
        const BytesPassthroughFetcher(),
        ...extraFetchers,
      ];

      final ownedBox = metadataBox;
      final ownedNetworkFetcher = createdNetworkFetcher;
      final manager = ImageCacheManager(
        l1: l1,
        l2: l2,
        fetchers: fetchers,
        keyGenerator: keyGenerator ?? Sha256CacheKeyGenerator(),
        compressor: compressor ??
            (enableCompression
                ? const AllImageCompressAdapter()
                : const NoopImageCompressor()),
        compressOptions: compressOptions,
        cleanupStrategy: cleanupStrategy,
        maxEntries: maxEntries,
        maxSizeBytes: maxSizeBytes,
        defaultTtl: defaultTtl,
        ttlResolver: ttlResolver,
        negativeCacheDuration: negativeCacheDuration,
        negativeCacheStatusCodes: negativeCacheStatusCodes,
        staleFallbackPolicy: staleFallbackPolicy,
        logger: logger,
        onDispose: () async {
          ownedNetworkFetcher.close();
          await ownedBox?.close(flushPending: true);
        },
      );

      _instance = manager;
      return manager;
    } catch (_) {
      networkFetcher?.close();
      await metadataBox?.close(flushPending: true);
      rethrow;
    } finally {
      _isInitializing = false;
    }
  }

  /// Disposes the configured manager without deleting persistent cache data.
  ///
  /// This method is idempotent. It throws [StateError] if initialization is
  /// currently in progress.
  static Future<void> dispose() async {
    if (_isInitializing) {
      throw StateError(
        'AllImageCache.dispose() cannot run while init() is in progress.',
      );
    }
    final manager = _instance;
    _instance = null;
    await manager?.dispose();
  }

  /// Overrides [instance] for tests.
  ///
  /// PT-BR: substitui [instance] em testes.
  @visibleForTesting
  static void debugOverride(ImageCacheManager manager) {
    _instance = manager;
  }

  /// Resets the singleton. Intended for tests.
  ///
  /// This does not dispose the current manager. Tests that initialized real
  /// resources should await [dispose] instead.
  ///
  /// PT-BR: reseta o singleton. Use em testes.
  @visibleForTesting
  static void debugReset() {
    _instance = null;
  }
}
