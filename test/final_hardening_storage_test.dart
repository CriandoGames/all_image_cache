import 'dart:io';
import 'dart:typed_data';

import 'package:all_image_cache/src/data/data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FileBytesStorage hardening', () {
    late Directory testRoot;
    late Directory cacheDirectory;

    setUp(() async {
      testRoot = await Directory.systemTemp.createTemp(
        'all_image_cache_final_hardening_',
      );
      cacheDirectory = Directory(
        '${testRoot.path}${Platform.pathSeparator}cache'
        '${Platform.pathSeparator}blobs',
      );
    });

    tearDown(() async {
      if (await testRoot.exists()) {
        await testRoot.delete(recursive: true);
      }
    });

    test('arbitrary logical keys cannot escape the cache directory', () async {
      final storage = FileBytesStorage(cacheDirectory.path);
      final bytes = Uint8List.fromList([1, 2, 3]);
      const keys = <String>['../outside', '../../outside', 'folder/inside'];

      for (final key in keys) {
        await storage.write(key, bytes);
        expect(await storage.read(key), bytes);
      }

      final cachePath = cacheDirectory.absolute.path.toLowerCase();
      final entities = await testRoot
          .list(recursive: true)
          .where((entity) => entity is File)
          .cast<File>()
          .toList();
      expect(entities, hasLength(keys.length));
      for (final file in entities) {
        expect(
          file.absolute.path.toLowerCase().startsWith(
            '$cachePath${Platform.pathSeparator}',
          ),
          isTrue,
          reason: '${file.path} escaped ${cacheDirectory.path}',
        );
        expect(
          file.parent.absolute.path.toLowerCase(),
          cachePath,
          reason: 'logical key created a nested path: ${file.path}',
        );
      }
    });

    test(
      'failed overwrite preserves the previous file bytes',
      () async {
        final storage = FileBytesStorage(cacheDirectory.path);
        final oldBytes = Uint8List.fromList([1, 1, 1]);
        final newBytes = Uint8List.fromList([2, 2, 2]);
        await storage.write('read-only', oldBytes);
        final file =
            (await cacheDirectory
                    .list()
                    .where((entity) => entity is File)
                    .cast<File>()
                    .single)
                .absolute;
        final result = await Process.run('attrib', ['+R', file.path]);
        expect(result.exitCode, 0);

        try {
          await expectLater(
            storage.write('read-only', newBytes),
            throwsA(isA<FileSystemException>()),
          );
        } finally {
          await Process.run('attrib', ['-R', file.path]);
        }

        expect(await storage.read('read-only'), oldBytes);
      },
      skip: !Platform.isWindows
          ? 'read-only overwrite failure injection is Windows-specific'
          : false,
    );
  });

  group('AllBoxImageCacheStore consistency', () {
    test('metadata failure rolls back newly written bytes', () async {
      final bytesStorage = InMemoryBytesStorage();
      final store = AllBoxImageCacheStore(
        metadata: _FailingPutBoxPort(),
        bytesStorage: bytesStorage,
      );

      await expectLater(
        store.write('orphan', Uint8List.fromList([1, 2, 3])),
        throwsStateError,
      );

      expect(await bytesStorage.read('orphan'), isNull);
    });

    test('size mismatch invalidates metadata and bytes', () async {
      final metadata = InMemoryBoxPort<Map<String, dynamic>>();
      final bytesStorage = InMemoryBytesStorage();
      final store = AllBoxImageCacheStore(
        metadata: metadata,
        bytesStorage: bytesStorage,
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      await bytesStorage.write('corrupt', Uint8List(50));
      await metadata.put('corrupt', <String, dynamic>{
        'sizeBytes': 100,
        'createdAt': now,
        'touchedAt': now,
        'expiresAt': null,
        'etag': null,
      });

      expect(await store.read('corrupt'), isNull);
      expect(await metadata.get('corrupt'), isNull);
      expect(await bytesStorage.read('corrupt'), isNull);
    });
  });
}

class _FailingPutBoxPort implements BoxPort<Map<String, dynamic>> {
  @override
  Future<void> clear() async {}

  @override
  Future<void> delete(String key) async {}

  @override
  Future<Map<String, dynamic>?> get(String key) async => null;

  @override
  Future<List<String>> keys() async => const [];

  @override
  Future<void> put(String key, Map<String, dynamic> value) async {
    throw StateError('metadata write failed');
  }
}
