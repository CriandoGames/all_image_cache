/// Barrel interno da camada de domínio — importado pela engine e pelos
/// adapters em `data/`. Não é o barrel público da lib (esse é
/// `lib/all_image_cache.dart`, na raiz).
library;

export 'contracts/cache_key_generator.dart';
export 'contracts/cache_logger.dart';
export 'contracts/cache_ttl_resolver.dart';
export 'contracts/cleanup_strategy.dart';
export 'contracts/image_cache_store.dart';
export 'contracts/image_compressor.dart';
export 'contracts/image_fetcher.dart';
export 'contracts/stale_fallback_policy.dart';
export 'models/cache_entry_meta.dart';
export 'models/cache_event.dart';
export 'models/image_source.dart';
