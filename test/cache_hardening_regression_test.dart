import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_image_cache/src/data/data.dart';
import 'package:all_image_cache/src/engine/image_cache_manager.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final source = NetworkImageSource('https://example.test/avatar.png');
  final generator = ValidationKeyGenerator();

  group('invalidation versus in-flight fetches', () {
    test('concurrent gets for the same source share one request', () async {
      final fetcher = _ControlledFetcher();
      final manager = _manager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetcher: fetcher,
      );

      final first = manager.getBytes(source);
      final second = manager.getBytes(source);
      expect(identical(first, second), isTrue);

      await fetcher.started.future;
      fetcher.complete(Uint8List.fromList([9, 9, 9]));

      expect(await first, [9, 9, 9]);
      expect(await second, [9, 9, 9]);
      expect(fetcher.callCount, 1);
    });

    test('concurrent refreshes coalesce after their invalidations', () async {
      final fetcher = _ControlledFetcher();
      final manager = _manager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetcher: fetcher,
      );

      final first = manager.refresh(source);
      final second = manager.refresh(source);
      await fetcher.started.future;
      fetcher.complete(Uint8List.fromList([8, 8, 8]));

      expect(await first, [8, 8, 8]);
      expect(await second, [8, 8, 8]);
      expect(fetcher.callCount, 1);
    });

    test('clear prevents an older fetch from repopulating L1 and L2', () async {
      final l1 = LruMemoryStore();
      final l2 = LruMemoryStore();
      final fetcher = _ControlledFetcher();
      final manager = _manager(l1: l1, l2: l2, fetcher: fetcher);
      final key = generator.generate(source);

      final request = manager.getBytes(source);
      await fetcher.started.future;

      await manager.clear();
      fetcher.complete(Uint8List.fromList([1, 2, 3]));

      expect(await request, [1, 2, 3]);
      expect(await l1.read(key), isNull);
      expect(await l2.read(key), isNull);
    });

    test('evict prevents an older fetch from repopulating its key', () async {
      final l1 = LruMemoryStore();
      final l2 = LruMemoryStore();
      final fetcher = _ControlledFetcher();
      final manager = _manager(l1: l1, l2: l2, fetcher: fetcher);
      final key = generator.generate(source);

      final request = manager.getBytes(source);
      await fetcher.started.future;

      await manager.evict(key);
      fetcher.complete(Uint8List.fromList([4, 5, 6]));

      expect(await request, [4, 5, 6]);
      expect(await l1.read(key), isNull);
      expect(await l2.read(key), isNull);
    });

    test('evictSource invalidates without exposing generated keys', () async {
      final l1 = LruMemoryStore();
      final l2 = LruMemoryStore();
      final manager = _manager(
        l1: l1,
        l2: l2,
        fetcher: _SequenceFetcher([
          Uint8List.fromList([7, 8, 9]),
        ]),
      );
      final key = generator.generate(source);

      await manager.getBytes(source);
      await manager.evictSource(source);

      expect(await l1.read(key), isNull);
      expect(await l2.read(key), isNull);
    });

    test('refresh wins when an older request finishes last', () async {
      final l1 = LruMemoryStore();
      final l2 = LruMemoryStore();
      final fetcher = _MultiControlledFetcher();
      final manager = _manager(l1: l1, l2: l2, fetcher: fetcher);
      final key = generator.generate(source);

      final oldRequest = manager.getBytes(source);
      await fetcher.started(0);

      final refreshRequest = manager.refresh(source);
      await fetcher.started(1);

      final freshBytes = Uint8List.fromList([2, 2, 2]);
      fetcher.complete(1, freshBytes);
      expect(await refreshRequest, freshBytes);

      final oldBytes = Uint8List.fromList([1, 1, 1]);
      fetcher.complete(0, oldBytes);
      expect(await oldRequest, oldBytes);

      expect((await l1.read(key))!.bytes, freshBytes);
      expect((await l2.read(key))!.bytes, freshBytes);
    });

    test(
      'refresh serializes against an older L2 write for the same key',
      () async {
        final l1 = LruMemoryStore();
        final l2 = _DelayedFirstWriteStore();
        final fetcher = _MultiControlledFetcher();
        final manager = _manager(l1: l1, l2: l2, fetcher: fetcher);
        final key = generator.generate(source);

        final oldRequest = manager.getBytes(source);
        await fetcher.started(0);
        fetcher.complete(0, Uint8List.fromList([1, 1, 1]));
        await l2.firstWriteStarted.future;

        final refreshRequest = manager.refresh(source);
        await Future<void>.delayed(Duration.zero);
        l2.releaseFirstWrite();
        expect(await oldRequest, [1, 1, 1]);

        await fetcher.started(1);
        final freshBytes = Uint8List.fromList([2, 2, 2]);
        fetcher.complete(1, freshBytes);
        expect(await refreshRequest, freshBytes);

        expect((await l1.read(key))!.bytes, freshBytes);
        expect((await l2.read(key))!.bytes, freshBytes);
      },
    );
  });

  group('negative-cache invalidation', () {
    test('clear removes negative entries', () async {
      final fetcher = _CountingErrorFetcher();
      final manager = _manager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetcher: fetcher,
        negativeCacheDuration: const Duration(minutes: 1),
      );

      await expectLater(
        manager.getBytes(source),
        throwsA(isA<ImageHttpException>()),
      );
      await manager.clear();
      await expectLater(
        manager.getBytes(source),
        throwsA(isA<ImageHttpException>()),
      );

      expect(fetcher.callCount, 2);
    });

    test('evict removes the negative entry for its key', () async {
      final fetcher = _CountingErrorFetcher();
      final manager = _manager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetcher: fetcher,
        negativeCacheDuration: const Duration(minutes: 1),
      );

      await expectLater(
        manager.getBytes(source),
        throwsA(isA<ImageHttpException>()),
      );
      await manager.evict(generator.generate(source));
      await expectLater(
        manager.getBytes(source),
        throwsA(isA<ImageHttpException>()),
      );

      expect(fetcher.callCount, 2);
    });
  });

  test('NetworkImageSource snapshots mutable headers at construction', () {
    final headers = <String, String>{'Authorization': 'Bearer A'};
    final mutableSource = NetworkImageSource(source.url, headers: headers);
    final equalSnapshot = NetworkImageSource(
      source.url,
      headers: const {'Authorization': 'Bearer A'},
    );
    final beforeHash = mutableSource.hashCode;
    final beforeKey = generator.generate(mutableSource);

    headers['Authorization'] = 'Bearer B';

    expect(mutableSource.headers, const {'Authorization': 'Bearer A'});
    expect(mutableSource, equalSnapshot);
    expect(mutableSource.hashCode, beforeHash);
    expect(generator.generate(mutableSource), beforeKey);
  });

  test('stale fallback does not freeze a provider token after TTL', () async {
    final fetcher = _ScriptedFetcher([
      Uint8List.fromList([1]),
      const ImageHttpException('temporary failure', statusCode: 500),
      Uint8List.fromList([2]),
    ]);
    final manager = _manager(
      l1: LruMemoryStore(),
      l2: LruMemoryStore(),
      fetcher: fetcher,
    );
    const ttl = Duration(milliseconds: 20);

    final firstToken = manager.obtainProviderCacheToken(source, ttl: ttl);
    expect(await manager.getBytes(source, ttl: ttl), [1]);
    await Future<void>.delayed(const Duration(milliseconds: 40));

    final staleToken = manager.obtainProviderCacheToken(source, ttl: ttl);
    expect(identical(staleToken, firstToken), isFalse);
    expect(await manager.getBytes(source, ttl: ttl), [1]);

    final retryToken = manager.obtainProviderCacheToken(source, ttl: ttl);
    expect(identical(retryToken, staleToken), isFalse);
    expect(await manager.getBytes(source, ttl: ttl), [2]);
    expect(fetcher.callCount, 3);
  });

  testWidgets('provider TTL bypasses an expired Flutter ImageCache frame', (
    tester,
  ) async {
    PaintingBinding.instance.imageCache.clear();
    final firstBytes = (await tester.runAsync(
      () => _solidPng(const ui.Color(0xFFFF0000)),
    ))!;
    final secondBytes = (await tester.runAsync(
      () => _solidPng(const ui.Color(0xFF0000FF)),
    ))!;
    final fetcher = _SequenceFetcher([firstBytes, secondBytes]);
    final manager = _manager(
      l1: LruMemoryStore(),
      l2: LruMemoryStore(),
      fetcher: fetcher,
    );
    const ttl = Duration(milliseconds: 20);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Image(
          image: CachedImageProvider(source, manager: manager, ttl: ttl),
        ),
      ),
    );
    await _waitForImage(tester);
    final firstImage = tester.widget<RawImage>(find.byType(RawImage)).image!;
    expect(await tester.runAsync(() => _rgba(firstImage)), [255, 0, 0, 255]);

    await tester.pumpWidget(const SizedBox.shrink());

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Image(
          image: CachedImageProvider(source, manager: manager, ttl: ttl),
        ),
      ),
    );
    await _waitForImage(tester);
    final secondImage = tester.widget<RawImage>(find.byType(RawImage)).image!;

    expect(fetcher.callCount, 2);
    expect(identical(secondImage, firstImage), isFalse);
    expect(await tester.runAsync(() => _rgba(secondImage)), [0, 0, 255, 255]);
    PaintingBinding.instance.imageCache.clear();
  });

  testWidgets(
    'manager clear invalidates only this manager provider identities',
    (tester) async {
      PaintingBinding.instance.imageCache.clear();
      final firstBytes = (await tester.runAsync(
        () => _solidPng(const ui.Color(0xFFFF0000)),
      ))!;
      final secondBytes = (await tester.runAsync(
        () => _solidPng(const ui.Color(0xFF0000FF)),
      ))!;
      final fetcher = _SequenceFetcher([firstBytes, secondBytes]);
      final manager = _manager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetcher: fetcher,
      );

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Image(image: CachedImageProvider(source, manager: manager)),
        ),
      );
      await _waitForImage(tester);
      final firstImage = tester.widget<RawImage>(find.byType(RawImage)).image!;
      expect(await tester.runAsync(() => _rgba(firstImage)), [255, 0, 0, 255]);

      await tester.pumpWidget(const SizedBox.shrink());
      await manager.clear();

      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Image(image: CachedImageProvider(source, manager: manager)),
        ),
      );
      await _waitForImage(tester);
      final secondImage = tester.widget<RawImage>(find.byType(RawImage)).image!;

      expect(fetcher.callCount, 2);
      expect(identical(secondImage, firstImage), isFalse);
      expect(await tester.runAsync(() => _rgba(secondImage)), [0, 0, 255, 255]);
      PaintingBinding.instance.imageCache.clear();
    },
  );
}

ImageCacheManager _manager({
  required ImageCacheStore l1,
  required ImageCacheStore l2,
  required ImageFetcher fetcher,
  Duration? negativeCacheDuration,
}) {
  return ImageCacheManager(
    l1: l1,
    l2: l2,
    fetchers: [fetcher],
    keyGenerator: ValidationKeyGenerator(),
    negativeCacheDuration: negativeCacheDuration,
  );
}

class _ControlledFetcher implements ImageFetcher {
  final started = Completer<void>();
  final _result = Completer<Uint8List>();
  int callCount = 0;

  void complete(Uint8List bytes) => _result.complete(bytes);

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) {
    callCount++;
    if (!started.isCompleted) started.complete();
    return _result.future;
  }
}

class _CountingErrorFetcher implements ImageFetcher {
  int callCount = 0;

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    callCount++;
    throw const ImageHttpException('not found', statusCode: 404);
  }
}

class _SequenceFetcher implements ImageFetcher {
  _SequenceFetcher(this.results);

  final List<Uint8List> results;
  int callCount = 0;

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    final result = results[callCount++];
    onProgress?.call(result.length, result.length);
    return result;
  }
}

class _ScriptedFetcher implements ImageFetcher {
  _ScriptedFetcher(this.results);

  final List<Object> results;
  int callCount = 0;

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    final result = results[callCount++];
    if (result is Uint8List) return result;
    throw result;
  }
}

class _MultiControlledFetcher implements ImageFetcher {
  final _started = <Completer<void>>[];
  final _results = <Completer<Uint8List>>[];

  Future<void> started(int index) async {
    while (_started.length <= index) {
      await Future<void>.delayed(Duration.zero);
    }
    await _started[index].future;
  }

  void complete(int index, Uint8List bytes) {
    _results[index].complete(bytes);
  }

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) {
    final started = Completer<void>()..complete();
    final result = Completer<Uint8List>();
    _started.add(started);
    _results.add(result);
    return result.future;
  }
}

class _DelayedFirstWriteStore implements ImageCacheStore {
  final _delegate = LruMemoryStore();
  final firstWriteStarted = Completer<void>();
  final _firstWriteRelease = Completer<void>();
  var _writeCount = 0;

  void releaseFirstWrite() => _firstWriteRelease.complete();

  @override
  Future<void> clear() => _delegate.clear();

  @override
  Future<void> delete(String key) => _delegate.delete(key);

  @override
  Future<List<CacheEntryMeta>> entries() => _delegate.entries();

  @override
  Future<CachedImageData?> read(String key) => _delegate.read(key);

  @override
  Future<CacheStoreStats> stats() => _delegate.stats();

  @override
  Future<void> touch(String key) => _delegate.touch(key);

  @override
  Future<void> write(
    String key,
    Uint8List bytes, {
    DateTime? expiresAt,
    String? etag,
  }) async {
    final writeIndex = _writeCount++;
    if (writeIndex == 0) {
      firstWriteStarted.complete();
      await _firstWriteRelease.future;
    }
    await _delegate.write(key, bytes, expiresAt: expiresAt, etag: etag);
  }
}

Future<Uint8List> _solidPng(ui.Color color) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(
    const ui.Rect.fromLTWH(0, 0, 1, 1),
    ui.Paint()..color = color,
  );
  final image = await recorder.endRecording().toImage(1, 1);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

Future<List<int>> _rgba(ui.Image image) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  return data!.buffer.asUint8List().toList(growable: false);
}

Future<void> _waitForImage(WidgetTester tester) async {
  for (var attempt = 0; attempt < 20; attempt++) {
    final rawImages = tester.widgetList<RawImage>(find.byType(RawImage));
    if (rawImages.any((rawImage) => rawImage.image != null)) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  fail('ImageProvider did not publish a decoded frame');
}
