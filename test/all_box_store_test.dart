import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:all_box/all_box.dart';
import 'package:all_image_cache/src/data/data.dart';
import 'package:all_image_cache/src/data/hash/local_sha256.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fake de [BytesStorage] só em memória, pra testar [AllBoxImageCacheStore]
/// sem tocar disco.
class _InMemoryBytesStorage implements BytesStorage {
  final Map<String, Uint8List> _data = {};

  @override
  Future<Uint8List?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, Uint8List bytes) async => _data[key] = bytes;

  @override
  Future<void> delete(String key) async => _data.remove(key);

  @override
  Future<void> clear() async => _data.clear();
}

void main() {
  group('AllBoxImageCacheStore (InMemoryBoxPort + bytes em memória)', () {
    late AllBoxImageCacheStore store;

    setUp(() {
      store = AllBoxImageCacheStore(
        metadata: InMemoryBoxPort<Map<String, dynamic>>(),
        bytesStorage: _InMemoryBytesStorage(),
      );
    });

    test('write + read devolve os mesmos bytes e meta', () async {
      final bytes = Uint8List.fromList([10, 20, 30]);
      await store.write('k1', bytes, etag: 'abc');

      final result = await store.read('k1');

      expect(result, isNotNull);
      expect(result!.bytes, equals(bytes));
      expect(result.meta.key, 'k1');
      expect(result.meta.sizeBytes, 3);
      expect(result.meta.etag, 'abc');
    });

    test('read de chave inexistente devolve null', () async {
      expect(await store.read('missing'), isNull);
    });

    test('touch atualiza touchedAt sem alterar os bytes', () async {
      final bytes = Uint8List.fromList([1]);
      await store.write('k1', bytes);
      final before = (await store.read('k1'))!.meta.touchedAt;

      await Future<void>.delayed(const Duration(milliseconds: 5));
      await store.touch('k1');

      final after = (await store.read('k1'))!.meta.touchedAt;
      expect(after.isAfter(before), isTrue);
    });

    test('delete remove metadado e bytes', () async {
      await store.write('k1', Uint8List.fromList([1]));
      await store.delete('k1');
      expect(await store.read('k1'), isNull);
    });

    test('clear remove tudo', () async {
      await store.write('a', Uint8List.fromList([1]));
      await store.write('b', Uint8List.fromList([2]));
      await store.clear();

      final stats = await store.stats();
      expect(stats.entryCount, 0);
    });

    test('entries/stats agregam corretamente', () async {
      await store.write('a', Uint8List.fromList([1, 2]));
      await store.write('b', Uint8List.fromList([1, 2, 3]));

      final entries = await store.entries();
      expect(entries.length, 2);

      final stats = await store.stats();
      expect(stats.entryCount, 2);
      expect(stats.totalSizeBytes, 5);
    });

    test('expiresAt é preservado no round-trip', () async {
      final expiresAt = DateTime.now().add(const Duration(days: 1));
      await store.write('k1', Uint8List.fromList([1]), expiresAt: expiresAt);

      final meta = (await store.read('k1'))!.meta;
      expect(
        meta.expiresAt!.millisecondsSinceEpoch,
        expiresAt.millisecondsSinceEpoch,
      );
    });

    test('bytes órfãos (apagados por fora) autolimpam o metadado', () async {
      final bytesStorage = _InMemoryBytesStorage();
      final metadata = InMemoryBoxPort<Map<String, dynamic>>();
      final s = AllBoxImageCacheStore(
        metadata: metadata,
        bytesStorage: bytesStorage,
      );

      await s.write('k1', Uint8List.fromList([1, 2]));
      await bytesStorage.delete('k1'); // simula arquivo sumindo por fora

      expect(await s.read('k1'), isNull);
      expect(await metadata.get('k1'), isNull); // autolimpou o índice órfão
    });
  });

  group(
    'AllBoxMetadataPort + FileBytesStorage (integração com all_box real)',
    () {
      late Directory tempDir;
      late AllBoxImageCacheStore store;

      setUp(() async {
        tempDir = await Directory.systemTemp.createTemp(
          'all_image_cache_test_',
        );
        await AllBox.memory('image_cache_test', initialData: const {});
        store = AllBoxImageCacheStore(
          metadata: AllBoxMetadataPort(AllBox('image_cache_test')),
          bytesStorage: FileBytesStorage(tempDir.path),
        );
      });

      tearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      test('write grava metadado no all_box e bytes em arquivo real', () async {
        final bytes = Uint8List.fromList(List.generate(50, (i) => i));
        await store.write('img1', bytes, etag: 'v1');

        final fromStore = await store.read('img1');
        expect(fromStore!.bytes, equals(bytes));
        expect(fromStore.meta.etag, 'v1');

        final file = File(
          '${tempDir.path}/${localSha256Hex(utf8.encode('img1'))}.blob',
        );
        expect(await file.exists(), isTrue);
        expect(await file.readAsBytes(), equals(bytes));
      });

      test('delete remove o arquivo físico', () async {
        await store.write('img1', Uint8List.fromList([1, 2, 3]));
        await store.delete('img1');

        final file = File(
          '${tempDir.path}/${localSha256Hex(utf8.encode('img1'))}.blob',
        );
        expect(await file.exists(), isFalse);
      });
    },
  );
}
