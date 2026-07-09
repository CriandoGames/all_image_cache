import 'dart:typed_data';

import '../models/cache_entry_meta.dart';

/// Bytes plus metadata returned by a cache store read.
///
/// PT-BR: par de bytes e metadados retornado por uma leitura do store.
class CachedImageData {
  const CachedImageData(this.bytes, this.meta);

  final Uint8List bytes;
  final CacheEntryMeta meta;
}

/// Persistence contract for cache layers.
///
/// The same contract is used by memory (L1), disk (L2), and custom stores.
///
/// PT-BR: contrato de persistencia usado por memoria (L1), disco (L2) e
/// stores customizados.
abstract interface class ImageCacheStore {
  Future<CachedImageData?> read(String key);

  Future<void> write(
    String key,
    Uint8List bytes, {
    DateTime? expiresAt,
    String? etag,
  });

  /// Updates only `touchedAt` without rewriting bytes.
  ///
  /// PT-BR: atualiza apenas `touchedAt`, sem reescrever os bytes.
  Future<void> touch(String key);

  Future<void> delete(String key);

  Future<void> clear();

  Future<List<CacheEntryMeta>> entries();

  Future<CacheStoreStats> stats();
}
