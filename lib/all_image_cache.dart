/// all_image_cache - Flutter image cache for network, file, and in-memory
/// images, with L1 memory cache, L2 disk cache, SVG support, optional
/// compression, stale fallback, negative caching, and ready-to-use widgets.
///
/// PT-BR: all_image_cache — cache de imagens (rede/arquivo/memória) com L1 em
/// memória, L2 via all_box, compressão opcional (all_image_compress) e
/// widgets Flutter prontos.
///
/// This is the only file consumers should import. Everything under `src/` is
/// implementation detail and may change between releases.
///
/// PT-BR: este e o unico arquivo importavel publicamente. Tudo em `src/` e
/// interno e pode mudar livremente entre versoes sem quebrar quem consome esta
/// lib.
///
/// ## Public API
///
/// Entry point:
/// - [AllImageCache.init] / [AllImageCache.instance] configure and access the
///   production engine. Most applications only need this.
///
/// Widgets:
/// - [CachedImage] ready-to-use raster widget with optional fade-in.
/// - [CachedSvgImage] ready-to-use SVG widget backed by `flutter_svg`.
/// - [CachedImageProvider] for APIs that require an `ImageProvider`, such as
///   `DecorationImage`.
///
/// Models:
/// - [ImageSource] (`NetworkImageSource`, `FileImageSource`,
///   `BytesImageSource`) describes where image bytes come from.
/// - [CacheEntryMeta], [CacheStoreStats], [CacheEvent], [CacheEventType].
///
/// Extension points:
/// - [ImageFetcher], [ImageCacheStore], [ImageCompressor],
///   [CleanupStrategy], [CacheKeyGenerator], [ImageCacheLogger], and
///   [StaleFallbackPolicy]. Implement these contracts and inject them through
///   [AllImageCache.init] or [ImageCacheManager].
///
/// Built-in implementations:
/// - [TtlCleanupStrategy] (default), [LruCleanupStrategy],
///   [NoCleanupStrategy].
/// - [Sha256CacheKeyGenerator] (default for [AllImageCache.init], versioned
///   SHA-256), [AllValidationsKeyGenerator] (backwards-compatible class name),
///   and [ValidationKeyGenerator] (injectable local deterministic hash).
/// - [NoopImageCompressor] (default), [NoopCacheLogger] (default).
///
/// Engine:
/// - [ImageCacheManager].
///
/// The 1.x compatibility boundary is documented in
/// `doc/public_api_1x.md`. Members annotated `@internal` or
/// `@visibleForTesting`, and direct imports from `src/`, are outside it.
///
/// PT-BR: a API publica inclui o ponto de entrada [AllImageCache], widgets,
/// modelos, contratos, implementacoes prontas dos contratos e
/// [ImageCacheManager]. Tudo que nao esta nesta lista (adapters de `all_box`,
/// fetchers nativos concretos, `LruMemoryStore`, etc.) e implementacao interna
/// de [AllImageCache.init] e pode mudar sem aviso entre versoes.
library;

export 'src/domain/contracts/cache_key_generator.dart';
export 'src/domain/contracts/cache_logger.dart';
export 'src/domain/contracts/cache_ttl_resolver.dart';
export 'src/domain/contracts/cleanup_strategy.dart';
export 'src/domain/contracts/image_cache_store.dart';
export 'src/domain/contracts/image_compressor.dart';
export 'src/domain/contracts/image_fetcher.dart';
export 'src/domain/contracts/stale_fallback_policy.dart';
export 'src/domain/models/cache_entry_meta.dart';
export 'src/domain/models/cache_event.dart';
export 'src/domain/models/image_source.dart';

// Built-in eviction strategies. Consumers may use these or implement
// CleanupStrategy directly.
export 'src/data/cleanup/ttl_cleanup_strategy.dart';

// Built-in key generators. Consumers may use these or implement
// CacheKeyGenerator directly.
export 'src/data/hash/all_validations_key_generator.dart';
export 'src/data/hash/validation_key_generator.dart';

// Engine and single configuration entry point.
export 'src/config/all_image_cache.dart';
export 'src/engine/image_cache_manager.dart' show ImageCacheManager;

// Ready-to-use Flutter widgets.
export 'src/presentation/cached_image.dart';
export 'src/presentation/cached_image_provider.dart';
export 'src/presentation/cached_svg_image.dart';
