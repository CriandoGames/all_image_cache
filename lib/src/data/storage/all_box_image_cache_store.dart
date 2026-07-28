import 'dart:typed_data';

import '../../domain/domain.dart';
import 'box_port.dart';
import 'bytes_storage.dart';
import 'cache_schema.dart';

/// Store L2 (disco). Combina dois colaboradores, cada um bom no que faz:
/// - [BoxPort] guarda o METADADO (registro pequeno: tamanho, timestamps,
///   etag) — na prática, um [AllBoxMetadataPort] por trás.
/// - [BytesStorage] guarda os BYTES da imagem em si — na prática, um
///   [FileBytesStorage] escrevendo direto no sistema de arquivos.
///
/// Nenhuma das duas classes internas conhece a outra; quem une é só esta
/// classe, e ela também não conhece `all_box` diretamente — só as portas.
class AllBoxImageCacheStore implements ImageCacheStore {
  AllBoxImageCacheStore({
    required BoxPort<Map<String, dynamic>> metadata,
    required BytesStorage bytesStorage,
  })  : _metadata = metadata,
        _bytesStorage = bytesStorage;

  final BoxPort<Map<String, dynamic>> _metadata;
  final BytesStorage _bytesStorage;

  @override
  Future<CachedImageData?> read(String key) async {
    final record = await _metadata.get(key);
    if (record == null) return null;

    final bytes = await _bytesStorage.read(key);
    if (bytes == null) {
      // Metadado sobrou sem os bytes (ex: arquivo apagado por fora do
      // nosso controle) — autolimpa o índice órfão em vez de mentir hit.
      await _metadata.delete(key);
      return null;
    }
    final meta = _tryMetaOf(key, record);
    if (meta == null || bytes.length != meta.sizeBytes) {
      await _bytesStorage.delete(key);
      await _metadata.delete(key);
      return null;
    }
    return CachedImageData(bytes, meta);
  }

  @override
  Future<void> write(
    String key,
    Uint8List bytes, {
    DateTime? expiresAt,
    String? etag,
  }) async {
    final now = DateTime.now();
    final record = <String, dynamic>{
      'schemaVersion': metadataSchemaVersion,
      'sizeBytes': bytes.length,
      'createdAt': now.millisecondsSinceEpoch,
      'touchedAt': now.millisecondsSinceEpoch,
      'expiresAt': expiresAt?.millisecondsSinceEpoch,
      'etag': etag,
    };
    final storage = _bytesStorage;
    if (storage is AtomicBytesStorage) {
      final transaction = await storage.beginWrite(key, bytes);
      try {
        await transaction.install();
        await _metadata.put(key, record);
        await transaction.commit();
      } catch (_) {
        await transaction.rollback();
        rethrow;
      }
      return;
    }

    await storage.write(key, bytes);
    try {
      await _metadata.put(key, record);
    } catch (_) {
      await storage.delete(key);
      rethrow;
    }
  }

  @override
  Future<void> touch(String key) async {
    final record = await _metadata.get(key);
    if (record == null) return;
    final updated = <String, dynamic>{
      ...record,
      'touchedAt': DateTime.now().millisecondsSinceEpoch,
    };
    final metadata = _metadata;
    if (metadata is OptimisticBoxPort<Map<String, dynamic>>) {
      await metadata.putOptimistic(key, updated);
    } else {
      await metadata.put(key, updated);
    }
  }

  @override
  Future<void> delete(String key) async {
    await _bytesStorage.delete(key);
    await _metadata.delete(key);
  }

  @override
  Future<void> clear() async {
    await _bytesStorage.clear();
    await _metadata.clear();
  }

  @override
  Future<List<CacheEntryMeta>> entries() async {
    final keys = await _metadata.keys();
    final result = <CacheEntryMeta>[];
    for (final key in keys) {
      final record = await _metadata.get(key);
      if (record == null) continue;
      final meta = _tryMetaOf(key, record);
      if (meta != null) {
        result.add(meta);
      } else {
        await _bytesStorage.delete(key);
        await _metadata.delete(key);
      }
    }
    return result;
  }

  @override
  Future<CacheStoreStats> stats() async {
    final all = await entries();
    final totalSize = all.fold<int>(0, (sum, e) => sum + e.sizeBytes);
    return CacheStoreStats(entryCount: all.length, totalSizeBytes: totalSize);
  }

  CacheEntryMeta? _tryMetaOf(String key, Map<String, dynamic> record) {
    try {
      final schema = record['schemaVersion'];
      if (schema != null && schema != metadataSchemaVersion) return null;

      final sizeBytes = record['sizeBytes'];
      final createdAtMs = record['createdAt'];
      final touchedAtMs = record['touchedAt'];
      final expiresAtMs = record['expiresAt'];
      final etag = record['etag'];
      if (sizeBytes is! int ||
          sizeBytes < 0 ||
          createdAtMs is! int ||
          touchedAtMs is! int ||
          (expiresAtMs != null && expiresAtMs is! int) ||
          (etag != null && etag is! String)) {
        return null;
      }

      return CacheEntryMeta(
        key: key,
        sizeBytes: sizeBytes,
        createdAt: DateTime.fromMillisecondsSinceEpoch(createdAtMs),
        touchedAt: DateTime.fromMillisecondsSinceEpoch(touchedAtMs),
        expiresAt: expiresAtMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(expiresAtMs as int),
        etag: etag as String?,
      );
    } on Object {
      return null;
    }
  }
}
