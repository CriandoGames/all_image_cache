import 'dart:typed_data';

import '../../domain/domain.dart';

/// Store L1: cache em memória usando [LinkedHashMap] (via `Map` comum, que
/// em Dart já preserva ordem de inserção). Cada leitura re-insere a chave
/// no fim, então a ordem de iteração vira, por construção, "menos
/// recentemente usado primeiro" — LRU sem estrutura extra.
///
/// Não tem TTL sozinho: [ImageCacheManager] é quem decide expiração,
/// olhando o `expiresAt` gravado em [CacheEntryMeta]. Este store só guarda
/// e ordena por uso.
class LruMemoryStore implements ImageCacheStore {
  LruMemoryStore({this.maxEntries = 100, this.maxSizeBytes});

  final int maxEntries;
  final int? maxSizeBytes;

  final Map<String, _Entry> _entries = <String, _Entry>{};
  int _totalSizeBytes = 0;

  @override
  Future<CachedImageData?> read(String key) async {
    final entry = _entries.remove(key);
    if (entry == null) return null;
    // Reinsere no fim = marca como recém-usado.
    _entries[key] = entry;
    return CachedImageData(entry.bytes, entry.meta);
  }

  @override
  Future<void> write(
    String key,
    Uint8List bytes, {
    DateTime? expiresAt,
    String? etag,
  }) async {
    final now = DateTime.now();
    final previous = _entries.remove(key);
    if (previous != null) {
      _totalSizeBytes -= previous.meta.sizeBytes;
    }
    _entries[key] = _Entry(
      bytes,
      CacheEntryMeta(
        key: key,
        sizeBytes: bytes.length,
        createdAt: now,
        touchedAt: now,
        expiresAt: expiresAt,
        etag: etag,
      ),
    );
    _totalSizeBytes += bytes.length;
    _evictIfNeeded();
  }

  @override
  Future<void> touch(String key) async {
    final entry = _entries.remove(key);
    if (entry == null) return;
    _entries[key] = _Entry(
      entry.bytes,
      entry.meta.copyWith(touchedAt: DateTime.now()),
    );
  }

  @override
  Future<void> delete(String key) async {
    final removed = _entries.remove(key);
    if (removed != null) {
      _totalSizeBytes -= removed.meta.sizeBytes;
    }
  }

  @override
  Future<void> clear() async {
    _entries.clear();
    _totalSizeBytes = 0;
  }

  @override
  Future<List<CacheEntryMeta>> entries() async {
    return _entries.values.map((e) => e.meta).toList(growable: false);
  }

  @override
  Future<CacheStoreStats> stats() async {
    return CacheStoreStats(
      entryCount: _entries.length,
      totalSizeBytes: _totalSizeBytes,
    );
  }

  /// Eviction simples por contagem (o cache de disco é quem aplica
  /// [CleanupStrategy] de verdade; a memória só evita crescer sem limite).
  void _evictIfNeeded() {
    while (_entries.isNotEmpty &&
        (_entries.length > maxEntries ||
            (maxSizeBytes != null && _totalSizeBytes > maxSizeBytes!))) {
      final removed = _entries.remove(_entries.keys.first)!;
      _totalSizeBytes -= removed.meta.sizeBytes;
    }
  }
}

class _Entry {
  _Entry(this.bytes, this.meta);

  final Uint8List bytes;
  final CacheEntryMeta meta;
}
