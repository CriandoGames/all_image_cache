import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:all_box/all_box.dart';
import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_image_cache/src/data/data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('physical blob isolation and lifecycle', () {
    late Directory testRoot;

    setUp(() async {
      testRoot = await Directory.systemTemp.createTemp(
        'all_image_cache_release_blockers_',
      );
    });

    tearDown(() async {
      await AllImageCache.dispose();
      if (await testRoot.exists()) {
        await testRoot.delete(recursive: true);
      }
    });

    test('containers use independent physical blob namespaces', () async {
      final pathA = blobDirectoryFor(testRoot.path, 'container-a');
      final pathB = blobDirectoryFor(testRoot.path, 'container-b');
      expect(pathA, isNot(pathB));

      final metadataA = InMemoryBoxPort<Map<String, dynamic>>();
      final metadataB = InMemoryBoxPort<Map<String, dynamic>>();
      final storeA = AllBoxImageCacheStore(
        metadata: metadataA,
        bytesStorage: FileBytesStorage(pathA),
      );
      final storeB = AllBoxImageCacheStore(
        metadata: metadataB,
        bytesStorage: FileBytesStorage(pathB),
      );

      await storeA.write('same-key', Uint8List.fromList([1, 1, 1]));
      await storeB.write('same-key', Uint8List.fromList([2, 2, 2]));
      await storeA.clear();

      expect(await storeA.read('same-key'), isNull);
      expect((await storeB.read('same-key'))!.bytes, [2, 2, 2]);
    });

    test(
      'reinit disposes the old manager and preserves other container',
      () async {
        final unique = testRoot.path.hashCode.abs();
        final sourceA = BytesImageSource(
          Uint8List.fromList([9]),
          uniqueKey: 'shared-source',
        );
        final managerA = await AllImageCache.init(
          cacheDirectoryPath: testRoot.path,
          containerName: 'release_a_$unique',
        );
        await managerA.putSourceBytes(sourceA, Uint8List.fromList([1]));

        final managerB = await AllImageCache.init(
          cacheDirectoryPath: testRoot.path,
          containerName: 'release_b_$unique',
        );
        expect(() => managerA.getBytes(sourceA), throwsA(isA<StateError>()));
        await managerB.putSourceBytes(sourceA, Uint8List.fromList([2]));
        await managerB.clear();

        final reopenedA = await AllImageCache.init(
          cacheDirectoryPath: testRoot.path,
          containerName: 'release_a_$unique',
        );
        final fromA = await reopenedA.getBytes(
          BytesImageSource(Uint8List.fromList([8]), uniqueKey: 'shared-source'),
        );
        expect(fromA, [1]);
      },
    );

    test('concurrent init calls fail predictably instead of racing', () async {
      final unique = testRoot.path.hashCode.abs();
      final first = AllImageCache.init(
        cacheDirectoryPath: testRoot.path,
        containerName: 'concurrent_first_$unique',
      );

      await expectLater(
        AllImageCache.init(
          cacheDirectoryPath: testRoot.path,
          containerName: 'concurrent_second_$unique',
        ),
        throwsStateError,
      );
      await first;
    });
  });

  group('safe stale fallback policy', () {
    final source = NetworkImageSource('https://example.test/private.png');
    final generator = ValidationKeyGenerator();

    test('expired authenticated entry is not returned for 401', () async {
      final l2 = LruMemoryStore();
      await _seedExpired(l2, generator.generate(source), [1, 2, 3]);
      final manager = _manager(
        l2: l2,
        fetcher: const _ErrorFetcher(
          ImageHttpException('unauthorized', statusCode: 401),
        ),
      );

      await expectLater(
        manager.getBytes(source),
        throwsA(
          isA<ImageHttpException>().having(
            (error) => error.statusCode,
            'statusCode',
            401,
          ),
        ),
      );
    });

    test('expired entry is returned for transient 503', () async {
      final l2 = LruMemoryStore();
      await _seedExpired(l2, generator.generate(source), [4, 5, 6]);
      final manager = _manager(
        l2: l2,
        fetcher: const _ErrorFetcher(
          ImageHttpException('unavailable', statusCode: 503),
        ),
      );

      expect(await manager.getBytes(source), [4, 5, 6]);
    });

    test('compressor failure does not silently return stale bytes', () async {
      final l2 = LruMemoryStore();
      await _seedExpired(l2, generator.generate(source), [7, 7, 7]);
      final manager = _manager(
        l2: l2,
        fetcher: _BytesFetcher(Uint8List.fromList([8, 8, 8])),
        compressor: const _ErrorCompressor(),
      );

      await expectLater(manager.getBytes(source), throwsStateError);
    });

    test('custom policy can explicitly allow a 404 stale fallback', () async {
      final l2 = LruMemoryStore();
      await _seedExpired(l2, generator.generate(source), [3, 2, 1]);
      final manager = _manager(
        l2: l2,
        fetcher: const _ErrorFetcher(
          ImageHttpException('missing', statusCode: 404),
        ),
        staleFallbackPolicy: (_, error) =>
            error is ImageHttpException && error.statusCode == 404,
      );

      expect(await manager.getBytes(source), [3, 2, 1]);
    });
  });

  test(
    '100 authenticated identities at the same URL stay isolated out of order',
    () async {
      final fetcher = _AuthenticatedControlledFetcher();
      final l1 = LruMemoryStore(maxEntries: 200);
      final l2 = LruMemoryStore(maxEntries: 200);
      final generator = Sha256CacheKeyGenerator();
      final manager = ImageCacheManager(
        l1: l1,
        l2: l2,
        fetchers: [fetcher],
        keyGenerator: generator,
      );
      final sources = <NetworkImageSource>[
        for (var id = 0; id < 100; id++)
          NetworkImageSource(
            'https://example.test/shared-avatar',
            headers: {'Authorization': 'Bearer $id'},
          ),
      ];
      final requests = <Future<Uint8List>>[
        for (final source in sources) manager.getBytes(source),
      ];
      await Future.wait([
        for (var id = 0; id < sources.length; id++) fetcher.started(id),
      ]);

      for (var id = sources.length - 1; id >= 0; id--) {
        fetcher.complete(id, Uint8List.fromList([id]));
      }

      for (var id = 0; id < requests.length; id++) {
        expect(await requests[id], [id], reason: 'consumer $id was crossed');
        final key = generator.generate(sources[id]);
        expect((await l1.read(key))!.bytes, [id]);
        expect((await l2.read(key))!.bytes, [id]);
      }
      await manager.dispose();
    },
  );

  group('atomic blob writes', () {
    late Directory directory;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp(
        'all_image_cache_atomic_',
      );
    });

    tearDown(() async {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    });

    test('successful write leaves only the committed target', () async {
      final storage = FileBytesStorage(directory.path);
      await storage.write('key', Uint8List.fromList([1, 2, 3]));

      final files = await directory
          .list()
          .where((entity) => entity is File)
          .cast<File>()
          .toList();
      expect(files, hasLength(1));
      expect(files.single.path, endsWith('.blob'));
      expect(await storage.read('key'), [1, 2, 3]);
    });

    test('metadata failure during overwrite restores previous bytes', () async {
      final metadata = InMemoryBoxPort<Map<String, dynamic>>();
      final bytesStorage = FileBytesStorage(directory.path);
      final store = AllBoxImageCacheStore(
        metadata: metadata,
        bytesStorage: bytesStorage,
      );
      await store.write('key', Uint8List.fromList([1, 1, 1]));

      final failingStore = AllBoxImageCacheStore(
        metadata: _FailingDelegatingBoxPort(metadata),
        bytesStorage: bytesStorage,
      );
      await expectLater(
        failingStore.write('key', Uint8List.fromList([2, 2, 2])),
        throwsStateError,
      );

      expect((await store.read('key'))!.bytes, [1, 1, 1]);
    });

    test(
      'crash after blob install invalidates same-size blob and old metadata',
      () async {
        final metadata = InMemoryBoxPort<Map<String, dynamic>>();
        final bytesStorage = FileBytesStorage(directory.path);
        final store = AllBoxImageCacheStore(
          metadata: metadata,
          bytesStorage: bytesStorage,
        );
        final bytesA = Uint8List.fromList(List<int>.filled(100, 1));
        final bytesB = Uint8List.fromList(List<int>.filled(100, 2));
        await store.write('key', bytesA);

        final interruptedWrite = await bytesStorage.beginWrite('key', bytesB);
        await interruptedWrite.install();
        // Simulate process termination: metadata.put(), commit(), and rollback()
        // are deliberately never called.

        final restartedStore = AllBoxImageCacheStore(
          metadata: metadata,
          bytesStorage: FileBytesStorage(directory.path),
        );

        expect(await restartedStore.read('key'), isNull);
        expect(await metadata.get('key'), isNull);
        expect(await directory.list().toList(), isEmpty);
      },
    );

    test('crash during first blob install is invalidated on startup', () async {
      final bytesStorage = FileBytesStorage(directory.path);
      final interruptedWrite = await bytesStorage.beginWrite(
        'new-key',
        Uint8List.fromList(List<int>.filled(100, 3)),
      );
      await interruptedWrite.install();
      // No previous target means there is no backup to reveal the incomplete
      // transaction. Recovery must rely on the durable transaction marker.

      final restarted = FileBytesStorage(directory.path);
      await restarted.recover();

      expect(await restarted.read('new-key'), isNull);
      expect(await directory.list().toList(), isEmpty);
    });

    test('startup recovery restores backup and removes orphan tmp', () async {
      final storage = FileBytesStorage(directory.path);
      await storage.write('key', Uint8List.fromList([4, 4, 4]));
      final target = (await directory
              .list()
              .where((entity) => entity is File)
              .cast<File>()
              .single)
          .absolute;
      final backup = File('${target.path}.bak-crash');
      await target.rename(backup.path);
      final temporary = File('${target.path}.tmp-crash');
      await temporary.writeAsBytes([9, 9]);

      final restarted = FileBytesStorage(directory.path);
      await restarted.recover();

      expect(await restarted.read('key'), [4, 4, 4]);
      final paths = await directory
          .list()
          .where((entity) => entity is File)
          .cast<File>()
          .map((file) => file.path)
          .toList();
      expect(paths, hasLength(1));
      expect(paths.single, endsWith('.blob'));
    });
  });

  group('all_box 1.0 persistence adapter', () {
    test('put awaits the save durability tier', () async {
      final storage = _RecordingAllBoxStorage();
      final name = 'all_image_cache_adapter_${identityHashCode(storage)}';
      final box = await AllBox.init(name, storage: storage);
      addTearDown(() => box.close(flushPending: false));
      final port = AllBoxMetadataPort(box);

      await port.put('key', <String, dynamic>{'value': 1});

      expect(storage.saveCalls, 1);
      expect(storage.lastMode, AllBoxPersistMode.save);
      expect(storage.persisted['key'], <String, dynamic>{'value': 1});
    });

    test(
      'failed durable put restores the previous in-memory metadata',
      () async {
        final storage = _RecordingAllBoxStorage(
          initial: <String, dynamic>{
            'key': <String, dynamic>{'value': 1},
          },
        );
        final errors = <AllBoxPersistenceError>[];
        final name = 'all_image_cache_failure_${identityHashCode(storage)}';
        final box = await AllBox.init(
          name,
          storage: storage,
          onPersistenceError: errors.add,
        );
        addTearDown(() => box.close(flushPending: false));
        final port = AllBoxMetadataPort(box);
        storage.failSaves = true;

        await expectLater(
          port.put('key', <String, dynamic>{'value': 2}),
          throwsStateError,
        );

        expect(box.read<Map<String, dynamic>>('key'), {'value': 1});
        expect(errors, isNotEmpty);
      },
    );

    test('optimistic metadata failures are reported asynchronously', () async {
      final storage = _RecordingAllBoxStorage();
      final errors = <AllBoxPersistenceError>[];
      final name = 'all_image_cache_async_${identityHashCode(storage)}';
      final box = await AllBox.init(
        name,
        storage: storage,
        flushDelay: Duration.zero,
        onPersistenceError: errors.add,
      );
      addTearDown(() => box.close(flushPending: false));
      final port = AllBoxMetadataPort(box);
      storage.failSaves = true;

      await port.putOptimistic('touch', <String, dynamic>{'value': 1});
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(errors, hasLength(1));
      expect(errors.single.operation, 'write');
      expect(errors.single.hasUnpersistedChanges, isTrue);
    });
  });

  group('metadata self-heal and clear barrier', () {
    test('malformed metadata is removed and treated as a miss', () async {
      final metadata = InMemoryBoxPort<Map<String, dynamic>>();
      final bytes = InMemoryBytesStorage();
      final store = AllBoxImageCacheStore(
        metadata: metadata,
        bytesStorage: bytes,
      );
      await bytes.write('bad', Uint8List.fromList([1, 2, 3]));
      await metadata.put('bad', <String, dynamic>{
        'schemaVersion': metadataSchemaVersion,
        'sizeBytes': 'three',
        'createdAt': 0,
        'touchedAt': 0,
      });

      expect(await store.read('bad'), isNull);
      expect(await metadata.get('bad'), isNull);
      expect(await bytes.read('bad'), isNull);
    });

    test('unknown metadata schema is a cold miss', () async {
      final metadata = InMemoryBoxPort<Map<String, dynamic>>();
      final bytes = InMemoryBytesStorage();
      final store = AllBoxImageCacheStore(
        metadata: metadata,
        bytesStorage: bytes,
      );
      await bytes.write('future', Uint8List.fromList([1]));
      await metadata.put('future', <String, dynamic>{
        'schemaVersion': metadataSchemaVersion + 1,
        'sizeBytes': 1,
        'createdAt': 0,
        'touchedAt': 0,
      });

      expect(await store.read('future'), isNull);
    });

    test('put started during clear survives after the clear barrier', () async {
      final l2 = _DelayedClearStore();
      final manager = ImageCacheManager(
        l1: LruMemoryStore(),
        l2: l2,
        fetchers: const [],
        keyGenerator: ValidationKeyGenerator(),
      );

      final clear = manager.clear();
      await l2.clearStarted.future;
      var putCompleted = false;
      final put = manager
          .putBytes('new', Uint8List.fromList([5]))
          .whenComplete(() => putCompleted = true);
      await Future<void>.delayed(Duration.zero);
      expect(putCompleted, isFalse);

      l2.releaseClear();
      await clear;
      await put;

      expect((await l2.read('new'))!.bytes, [5]);
    });

    test(
      'disposed manager rejects new work and old fetch cannot persist',
      () async {
        final l1 = LruMemoryStore();
        final l2 = LruMemoryStore();
        final fetcher = _ControlledFetcher();
        var disposeCalls = 0;
        final manager = ImageCacheManager(
          l1: l1,
          l2: l2,
          fetchers: [fetcher],
          keyGenerator: ValidationKeyGenerator(),
          onDispose: () => disposeCalls++,
        );
        final source = NetworkImageSource('https://example.test/late.png');

        final request = manager.getBytes(source);
        await fetcher.started.future;
        await manager.dispose();
        await manager.dispose();
        fetcher.complete(Uint8List.fromList([6, 6, 6]));

        expect(await request, [6, 6, 6]);
        expect((await l1.stats()).entryCount, 0);
        expect((await l2.stats()).entryCount, 0);
        expect(disposeCalls, 1);
        expect(() => manager.getBytes(source), throwsStateError);
      },
    );
  });
}

Future<void> _seedExpired(ImageCacheStore store, String key, List<int> bytes) {
  return store.write(
    key,
    Uint8List.fromList(bytes),
    expiresAt: DateTime.now().subtract(const Duration(seconds: 1)),
  );
}

ImageCacheManager _manager({
  required ImageCacheStore l2,
  required ImageFetcher fetcher,
  ImageCompressor compressor = const NoopImageCompressor(),
  StaleFallbackPolicy staleFallbackPolicy = defaultStaleFallbackPolicy,
}) {
  return ImageCacheManager(
    l1: LruMemoryStore(),
    l2: l2,
    fetchers: [fetcher],
    keyGenerator: ValidationKeyGenerator(),
    compressor: compressor,
    staleFallbackPolicy: staleFallbackPolicy,
  );
}

class _ErrorFetcher implements ImageFetcher {
  const _ErrorFetcher(this.error);

  final Object error;

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    throw error;
  }
}

class _BytesFetcher implements ImageFetcher {
  const _BytesFetcher(this.bytes);

  final Uint8List bytes;

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    return bytes;
  }
}

class _ErrorCompressor implements ImageCompressor {
  const _ErrorCompressor();

  @override
  Future<Uint8List> compress(Uint8List bytes, ImageCompressOptions options) {
    throw StateError('compressor failed');
  }
}

class _FailingDelegatingBoxPort implements BoxPort<Map<String, dynamic>> {
  _FailingDelegatingBoxPort(this.delegate);

  final BoxPort<Map<String, dynamic>> delegate;

  @override
  Future<void> clear() => delegate.clear();

  @override
  Future<void> delete(String key) => delegate.delete(key);

  @override
  Future<Map<String, dynamic>?> get(String key) => delegate.get(key);

  @override
  Future<List<String>> keys() => delegate.keys();

  @override
  Future<void> put(String key, Map<String, dynamic> value) {
    throw StateError('metadata write failed');
  }
}

class _RecordingAllBoxStorage implements AllBoxStorage {
  _RecordingAllBoxStorage({Map<String, dynamic>? initial})
      : persisted = Map<String, dynamic>.from(initial ?? const {});

  Map<String, dynamic> persisted;
  int saveCalls = 0;
  AllBoxPersistMode? lastMode;
  bool failSaves = false;

  @override
  Future<void> close() async {}

  @override
  Future<void> delete() async {
    persisted = <String, dynamic>{};
  }

  @override
  Future<bool> hasPersistedData() async => persisted.isNotEmpty;

  @override
  Future<Map<String, dynamic>> load() async {
    return Map<String, dynamic>.from(persisted);
  }

  @override
  Future<void> save(
    Map<String, dynamic> snapshot, {
    required AllBoxPersistMode mode,
  }) async {
    saveCalls++;
    lastMode = mode;
    if (failSaves) throw StateError('save failed');
    persisted = Map<String, dynamic>.from(snapshot);
  }
}

class _DelayedClearStore extends LruMemoryStore {
  final clearStarted = Completer<void>();
  final _clearRelease = Completer<void>();

  void releaseClear() => _clearRelease.complete();

  @override
  Future<void> clear() async {
    clearStarted.complete();
    await _clearRelease.future;
    await super.clear();
  }
}

class _ControlledFetcher implements ImageFetcher {
  final started = Completer<void>();
  final _result = Completer<Uint8List>();

  void complete(Uint8List bytes) => _result.complete(bytes);

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) {
    started.complete();
    return _result.future;
  }
}

class _AuthenticatedControlledFetcher implements ImageFetcher {
  final _requests = <int, _AuthenticatedRequest>{};

  Future<void> started(int id) async {
    while (!_requests.containsKey(id)) {
      await Future<void>.delayed(Duration.zero);
    }
    await _requests[id]!.started.future;
  }

  void complete(int id, Uint8List bytes) {
    _requests[id]!.result.complete(bytes);
  }

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) {
    final network = source as NetworkImageSource;
    final authorization = network.headers!['Authorization']!;
    final id = int.parse(authorization.substring('Bearer '.length));
    final request = _AuthenticatedRequest();
    _requests[id] = request;
    request.started.complete();
    return request.result.future;
  }
}

class _AuthenticatedRequest {
  final started = Completer<void>();
  final result = Completer<Uint8List>();
}
