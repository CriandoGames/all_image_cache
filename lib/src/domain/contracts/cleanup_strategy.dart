import '../models/cache_entry_meta.dart';

/// Decides which cache keys should be evicted when limits are exceeded.
///
/// PT-BR: decide quais chaves devem ser removidas quando `maxEntries` e/ou
/// `maxSizeBytes` sao excedidos.
abstract interface class CleanupStrategy {
  /// Returns the keys to evict, in eviction order.
  ///
  /// PT-BR: retorna as chaves a remover, na ordem de remocao.
  List<String> selectForEviction({
    required List<CacheEntryMeta> entries,
    required int? maxEntries,
    required int? maxSizeBytes,
  });
}

/// Cleanup strategy that never evicts anything.
///
/// PT-BR: estrategia que nunca remove nada.
class NoCleanupStrategy implements CleanupStrategy {
  const NoCleanupStrategy();

  @override
  List<String> selectForEviction({
    required List<CacheEntryMeta> entries,
    required int? maxEntries,
    required int? maxSizeBytes,
  }) =>
      const [];
}
