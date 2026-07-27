import 'dart:typed_data';

import '../../domain/domain.dart';
import 'box_port.dart';
import 'bytes_storage.dart';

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
  }) : _metadata = metadata,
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
    if (bytes.length != record['sizeBytes']) {
      await _bytesStorage.delete(key);
      await _metadata.delete(key);
      return null;
    }
    return CachedImageData(bytes, _metaOf(key, record));
  }

  @override
  Future<void> write(
    String key,
    Uint8List bytes, {
    DateTime? expiresAt,
    String? etag,
  }) async {
    final now = DateTime.now();
    await _bytesStorage.write(key, bytes);
    try {
      await _metadata.put(key, <String, dynamic>{
        'sizeBytes': bytes.length,
        'createdAt': now.millisecondsSinceEpoch,
        'touchedAt': now.millisecondsSinceEpoch,
        'expiresAt': expiresAt?.millisecondsSinceEpoch,
        'etag': etag,
      });
    } catch (_) {
      await _bytesStorage.delete(key);
      rethrow;
    }
  }

  @override
  Future<void> touch(String key) async {
    final record = await _metadata.get(key);
    if (record == null) return;
    await _metadata.put(key, {
      ...record,
      'touchedAt': DateTime.now().millisecondsSinceEpoch,
    });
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
      if (record != null) result.add(_metaOf(key, record));
    }
    return result;
  }

  @override
  Future<CacheStoreStats> stats() async {
    final all = await entries();
    final totalSize = all.fold<int>(0, (sum, e) => sum + e.sizeBytes);
    return CacheStoreStats(entryCount: all.length, totalSizeBytes: totalSize);
  }

  CacheEntryMeta _metaOf(String key, Map<String, dynamic> record) {
    final expiresAtMs = record['expiresAt'] as int?;
    return CacheEntryMeta(
      key: key,
      sizeBytes: record['sizeBytes'] as int,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        record['createdAt'] as int,
      ),
      touchedAt: DateTime.fromMillisecondsSinceEpoch(
        record['touchedAt'] as int,
      ),
      expiresAt: expiresAtMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(expiresAtMs),
      etag: record['etag'] as String?,
    );
  }
}
