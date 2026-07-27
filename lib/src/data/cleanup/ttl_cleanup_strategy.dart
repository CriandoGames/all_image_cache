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
    if (_alreadyWithinLimits(entries, maxEntries, maxSizeBytes)) {
      return const [];
    }
    if (maxSizeBytes == null && maxEntries != null) {
      return _selectCountOnly(
        entries,
        entries.length - maxEntries,
        _byExpirySoonestFirst,
      );
    }
    final sorted = [...entries]..sort(_byExpirySoonestFirst);
    return _selectUntilWithinLimits(sorted, maxEntries, maxSizeBytes);
  }

  int _byExpirySoonestFirst(CacheEntryMeta a, CacheEntryMeta b) {
    final aExpiry = a.expiresAt;
    final bExpiry = b.expiresAt;
    if (aExpiry == null) return bExpiry == null ? 0 : 1;
    if (bExpiry == null) return -1;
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
    if (_alreadyWithinLimits(entries, maxEntries, maxSizeBytes)) {
      return const [];
    }
    if (maxSizeBytes == null && maxEntries != null) {
      return _selectCountOnly(
        entries,
        entries.length - maxEntries,
        _byTouchedOldestFirst,
      );
    }
    final sorted = [...entries]..sort(_byTouchedOldestFirst);
    return _selectUntilWithinLimits(sorted, maxEntries, maxSizeBytes);
  }

  int _byTouchedOldestFirst(CacheEntryMeta a, CacheEntryMeta b) {
    return a.touchedAt.compareTo(b.touchedAt);
  }
}

List<String> _selectCountOnly(
  List<CacheEntryMeta> entries,
  int count,
  int Function(CacheEntryMeta a, CacheEntryMeta b) compare,
) {
  if (count <= 0) return const [];
  if (count * 4 > entries.length) {
    final sorted = [...entries]..sort(compare);
    return sorted.take(count).map((entry) => entry.key).toList(growable: false);
  }

  final selected = <CacheEntryMeta>[];
  for (final entry in entries) {
    var low = 0;
    var high = selected.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (compare(entry, selected[middle]) < 0) {
        high = middle;
      } else {
        low = middle + 1;
      }
    }
    if (low >= count) continue;
    selected.insert(low, entry);
    if (selected.length > count) selected.removeLast();
  }
  return selected.map((entry) => entry.key).toList(growable: false);
}

bool _alreadyWithinLimits(
  List<CacheEntryMeta> entries,
  int? maxEntries,
  int? maxSizeBytes,
) {
  if (maxEntries != null && entries.length > maxEntries) return false;
  if (maxSizeBytes == null) return true;

  var totalSize = 0;
  for (final entry in entries) {
    totalSize += entry.sizeBytes;
    if (totalSize > maxSizeBytes) return false;
  }
  return true;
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
