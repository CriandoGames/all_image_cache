import '../../domain/domain.dart';

/// Evicts entries that expire first.
///
/// PT-BR: remove primeiro entradas mais proximas de expirar.
class TtlCleanupStrategy implements CleanupStrategy {
  const TtlCleanupStrategy();

  @override
  List<String> selectForEviction({
    required List<CacheEntryMeta> entries,
    required int? maxEntries,
    required int? maxSizeBytes,
  }) {
    final sorted = [...entries]..sort(_byExpirySoonestFirst);
    return _selectUntilWithinLimits(sorted, maxEntries, maxSizeBytes);
  }

  int _byExpirySoonestFirst(CacheEntryMeta a, CacheEntryMeta b) {
    final aExpiry =
        a.expiresAt ?? DateTime.now().add(const Duration(days: 3650));
    final bExpiry =
        b.expiresAt ?? DateTime.now().add(const Duration(days: 3650));
    return aExpiry.compareTo(bExpiry);
  }
}

/// Evicts the least recently touched entries first.
///
/// PT-BR: remove primeiro as entradas menos recentemente usadas.
class LruCleanupStrategy implements CleanupStrategy {
  const LruCleanupStrategy();

  @override
  List<String> selectForEviction({
    required List<CacheEntryMeta> entries,
    required int? maxEntries,
    required int? maxSizeBytes,
  }) {
    final sorted = [...entries]
      ..sort((a, b) => a.touchedAt.compareTo(b.touchedAt));
    return _selectUntilWithinLimits(sorted, maxEntries, maxSizeBytes);
  }
}

List<String> _selectUntilWithinLimits(
  List<CacheEntryMeta> sortedForEviction,
  int? maxEntries,
  int? maxSizeBytes,
) {
  var remainingCount = sortedForEviction.length;
  var remainingSize = sortedForEviction.fold<int>(
    0,
    (sum, e) => sum + e.sizeBytes,
  );

  final toEvict = <String>[];
  for (final entry in sortedForEviction) {
    final overCount = maxEntries != null && remainingCount > maxEntries;
    final overSize = maxSizeBytes != null && remainingSize > maxSizeBytes;
    if (!overCount && !overSize) break;

    toEvict.add(entry.key);
    remainingCount -= 1;
    remainingSize -= entry.sizeBytes;
  }
  return toEvict;
}
