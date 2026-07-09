import '../models/cache_event.dart';

/// Receives structured cache events emitted by the engine.
///
/// Use it to plug cache traces into your logger, analytics, test recorder, or
/// debugging console.
///
/// PT-BR: recebe eventos estruturados emitidos pela engine de cache.
abstract interface class ImageCacheLogger {
  void log(CacheEvent event);
}

/// Logger that intentionally does nothing.
///
/// PT-BR: logger nulo; nao faz nada.
class NoopCacheLogger implements ImageCacheLogger {
  const NoopCacheLogger();

  @override
  void log(CacheEvent event) {}
}
