/// Event types emitted by [ImageCacheLogger].
///
/// PT-BR: tipos de evento emitidos para [ImageCacheLogger].
enum CacheEventType {
  hitMemory,
  hitDisk,
  hitStale,
  miss,
  fetchStart,
  fetchSuccess,
  fetchError,
  negativeCacheHit,
  negativeCached,
  compressed,
  stored,
  evicted,
  cleared,
  persistenceError,
}

/// Immutable cache event emitted at fixed points in the cache flow.
///
/// [data] is intentionally flexible so each event can attach useful context
/// such as byte counts, status codes, or compression ratios.
///
/// PT-BR: evento imutavel emitido em pontos fixos do fluxo de cache.
class CacheEvent {
  const CacheEvent(this.type, {required this.key, this.error, this.data});

  final CacheEventType type;
  final String key;
  final Object? error;
  final Map<String, Object?>? data;

  @override
  String toString() => 'CacheEvent(${type.name}, key: $key, data: $data)';
}
