/// Metadata for a cached image entry.
///
/// It does not contain image bytes, only the data needed to decide hit/miss,
/// expiration, statistics, and eviction.
///
/// PT-BR: metadados de uma entrada de cache; nao contem os bytes da imagem.
class CacheEntryMeta {
  const CacheEntryMeta({
    required this.key,
    required this.sizeBytes,
    required this.createdAt,
    required this.touchedAt,
    this.expiresAt,
    this.etag,
  });

  final String key;
  final int sizeBytes;
  final DateTime createdAt;

  /// Updated when the entry is touched/read. Used by LRU strategies.
  ///
  /// PT-BR: atualizado em leituras/hits e usado por estrategias LRU.
  final DateTime touchedAt;

  /// Expiration instant. `null` means no known expiration.
  ///
  /// PT-BR: instante de expiracao; `null` significa sem expiracao conhecida.
  final DateTime? expiresAt;

  /// Optional entity tag for conditional validation.
  ///
  /// PT-BR: ETag opcional para validacao condicional.
  final String? etag;

  bool get isExpired => expiresAt != null && DateTime.now().isAfter(expiresAt!);

  CacheEntryMeta copyWith({
    int? sizeBytes,
    DateTime? touchedAt,
    DateTime? expiresAt,
    String? etag,
  }) {
    return CacheEntryMeta(
      key: key,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      createdAt: createdAt,
      touchedAt: touchedAt ?? this.touchedAt,
      expiresAt: expiresAt ?? this.expiresAt,
      etag: etag ?? this.etag,
    );
  }
}

/// Aggregated statistics for one `ImageCacheStore` implementation.
///
/// `ImageCacheManager.l2Stats()` returns this model for the manager's L2
/// store. It does not aggregate L1, L2, and Flutter's decoded image cache.
///
/// PT-BR: snapshot agregado do estado do store.
class CacheStoreStats {
  const CacheStoreStats({
    required this.entryCount,
    required this.totalSizeBytes,
  });

  final int entryCount;
  final int totalSizeBytes;
}
