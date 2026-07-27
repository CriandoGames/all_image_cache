import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_image_cache/src/data/data.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final source = NetworkImageSource('https://example.test/final-hardening.png');
  final generator = ValidationKeyGenerator();

  group('authoritative putBytes', () {
    test('putBytes wins over an older in-flight fetch', () async {
      final l1 = LruMemoryStore();
      final l2 = LruMemoryStore();
      final fetcher = _ControlledFetcher();
      final manager = _manager(l1: l1, l2: l2, fetcher: fetcher);
      final key = generator.generate(source);
      final oldBytes = Uint8List.fromList([1, 1, 1]);
      final newBytes = Uint8List.fromList([2, 2, 2]);

      final oldRequest = manager.getBytes(source);
      await fetcher.started.future;

      await manager.putBytes(key, newBytes);
      fetcher.complete(oldBytes);

      expect(await oldRequest, oldBytes);
      expect((await l1.read(key))!.bytes, newBytes);
      expect((await l2.read(key))!.bytes, newBytes);
    });

    test('putBytes invalidates a negative cache entry', () async {
      final l1 = LruMemoryStore();
      final l2 = LruMemoryStore();
      final fetcher = _CountingNotFoundFetcher();
      final manager = _manager(
        l1: l1,
        l2: l2,
        fetcher: fetcher,
        negativeCacheDuration: const Duration(minutes: 1),
      );
      final bytes = Uint8List.fromList([4, 5, 6]);

      await expectLater(
        manager.getBytes(source),
        throwsA(isA<ImageHttpException>()),
      );
      await manager.putBytes(generator.generate(source), bytes);

      expect(await manager.getBytes(source), bytes);
      expect(fetcher.callCount, 1);
    });

    testWidgets('putBytes invalidates the CachedImageProvider identity', (
      tester,
    ) async {
      PaintingBinding.instance.imageCache.clear();
      final firstBytes = (await tester.runAsync(
        () => _solidPng(const ui.Color(0xFFFF0000)),
      ))!;
      final secondBytes = (await tester.runAsync(
        () => _solidPng(const ui.Color(0xFF0000FF)),
      ))!;
      final manager = _manager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetcher: _SequenceFetcher([firstBytes]),
      );

      await tester.pumpWidget(_providerImage(source, manager));
      await _waitForImage(tester);
      final firstImage = tester.widget<RawImage>(find.byType(RawImage)).image!;
      expect(await tester.runAsync(() => _rgba(firstImage)), [255, 0, 0, 255]);

      await tester.pumpWidget(const SizedBox.shrink());
      await manager.putBytes(generator.generate(source), secondBytes);
      await tester.pumpWidget(_providerImage(source, manager));
      await _waitForImage(tester);

      final secondImage = tester.widget<RawImage>(find.byType(RawImage)).image!;
      expect(identical(secondImage, firstImage), isFalse);
      expect(await tester.runAsync(() => _rgba(secondImage)), [0, 0, 255, 255]);
      PaintingBinding.instance.imageCache.clear();
    });

    test('putSourceBytes derives the key and stores source bytes', () async {
      final l1 = LruMemoryStore();
      final l2 = LruMemoryStore();
      final manager = _manager(
        l1: l1,
        l2: l2,
        fetcher: _SequenceFetcher(const []),
      );
      final bytes = Uint8List.fromList([7, 8, 9]);

      await manager.putSourceBytes(source, bytes);

      final key = generator.generate(source);
      expect((await l1.read(key))!.bytes, bytes);
      expect((await l2.read(key))!.bytes, bytes);
      expect(await manager.getBytes(source), bytes);
    });

    test('mutating putBytes input cannot alter cached bytes', () async {
      final manager = _manager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetcher: _SequenceFetcher(const []),
      );
      final bytes = Uint8List.fromList([11, 22, 33]);

      await manager.putBytes(generator.generate(source), bytes);
      bytes[0] = 99;

      expect(await manager.getBytes(source), [11, 22, 33]);
    });

    test('refresh started after putBytes wins the final cache state', () async {
      final l1 = LruMemoryStore();
      final l2 = _DelayedFirstWriteStore();
      final fetcher = _ControlledFetcher();
      final manager = _manager(l1: l1, l2: l2, fetcher: fetcher);
      final key = generator.generate(source);
      final putBytes = Uint8List.fromList([3, 3, 3]);
      final refreshBytes = Uint8List.fromList([4, 4, 4]);

      final put = manager.putBytes(key, putBytes);
      await l2.firstWriteStarted.future;
      final refresh = manager.refresh(source);
      await Future<void>.delayed(Duration.zero);
      l2.releaseFirstWrite();
      await put;

      await fetcher.started.future;
      fetcher.complete(refreshBytes);
      expect(await refresh, refreshBytes);
      expect((await l1.read(key))!.bytes, refreshBytes);
      expect((await l2.read(key))!.bytes, refreshBytes);
    });
  });

  group('decode failure recovery', () {
    testWidgets('CachedImage refetches after invalid raster bytes', (
      tester,
    ) async {
      PaintingBinding.instance.imageCache.clear();
      final validBytes = (await tester.runAsync(
        () => _solidPng(const ui.Color(0xFF00FF00)),
      ))!;
      final fetcher = _SequenceFetcher([
        Uint8List.fromList([0, 1, 2, 3]),
        validBytes,
      ]);
      final manager = _manager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetcher: fetcher,
      );

      await tester.pumpWidget(_cachedImage(source, manager, key: 'first'));
      await _waitForText(tester, 'raster-error');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(_cachedImage(source, manager, key: 'second'));
      await _waitForImage(tester);

      expect(fetcher.callCount, 2);
      final image = tester.widget<RawImage>(find.byType(RawImage)).image!;
      expect(await tester.runAsync(() => _rgba(image)), [0, 255, 0, 255]);
      PaintingBinding.instance.imageCache.clear();
    });

    testWidgets('CachedImageProvider refetches after invalid raster bytes', (
      tester,
    ) async {
      PaintingBinding.instance.imageCache.clear();
      final validBytes = (await tester.runAsync(
        () => _solidPng(const ui.Color(0xFF0000FF)),
      ))!;
      final fetcher = _SequenceFetcher([
        Uint8List.fromList([9, 8, 7, 6]),
        validBytes,
      ]);
      final manager = _manager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetcher: fetcher,
      );

      await tester.pumpWidget(
        _providerImage(source, manager, errorText: 'provider-error'),
      );
      await _waitForText(tester, 'provider-error');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(_providerImage(source, manager));
      await _waitForImage(tester);

      expect(fetcher.callCount, 2);
      final image = tester.widget<RawImage>(find.byType(RawImage)).image!;
      expect(await tester.runAsync(() => _rgba(image)), [0, 0, 255, 255]);
      PaintingBinding.instance.imageCache.clear();
    });

    testWidgets('CachedSvgImage refetches after invalid SVG bytes', (
      tester,
    ) async {
      final invalidSvg = Uint8List.fromList(
        utf8.encode('<svg xmlns="http://www.w3.org/2000/svg"><broken></svg>'),
      );
      final validSvg = Uint8List.fromList(
        utf8.encode(
          '<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1">'
          '<rect width="1" height="1" fill="#00ff00"/>'
          '</svg>',
        ),
      );
      final fetcher = _SequenceFetcher([invalidSvg, validSvg]);
      final manager = _manager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetcher: fetcher,
      );

      await tester.pumpWidget(_cachedSvg(source, manager, key: 'first-svg'));
      await _waitForText(tester, 'svg-error');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(_cachedSvg(source, manager, key: 'second-svg'));
      await _waitUntil(
        tester,
        () =>
            find.byType(SvgPicture).evaluate().isNotEmpty &&
            find.text('svg-error').evaluate().isEmpty,
        'valid SVG did not render',
      );

      expect(fetcher.callCount, 2);
    });
  });

  test('consumer mutation cannot corrupt cached Uint8List bytes', () async {
    final original = Uint8List.fromList([10, 20, 30, 40]);
    final manager = _manager(
      l1: LruMemoryStore(),
      l2: LruMemoryStore(),
      fetcher: _SequenceFetcher([original]),
    );

    final first = await manager.getBytes(source);
    final snapshot = Uint8List.fromList(first);
    try {
      first[0] ^= 0xff;
    } on UnsupportedError {
      // An immutable view is an accepted zero-copy outcome.
    }

    final second = await manager.getBytes(source);
    expect(second, snapshot);
  });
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

Widget _providerImage(
  ImageSource source,
  ImageCacheManager manager, {
  String? errorText,
}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Image(
      image: CachedImageProvider(source, manager: manager),
      errorBuilder: errorText == null
          ? null
          : (context, error, stackTrace) => Text(errorText),
    ),
  );
}

Widget _cachedImage(
  ImageSource source,
  ImageCacheManager manager, {
  required String key,
}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: CachedImage(
      key: ValueKey<String>(key),
      source: source,
      manager: manager,
      fadeInDuration: Duration.zero,
      errorBuilder: (context, error) => const Text('raster-error'),
    ),
  );
}

Widget _cachedSvg(
  ImageSource source,
  ImageCacheManager manager, {
  required String key,
}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: CachedSvgImage(
      key: ValueKey<String>(key),
      source: source,
      manager: manager,
      fadeInDuration: Duration.zero,
      errorBuilder: (context, error) => const Text('svg-error'),
    ),
  );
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
    if (!started.isCompleted) started.complete();
    return _result.future;
  }
}

class _CountingNotFoundFetcher implements ImageFetcher {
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
    final bytes = results[callCount++];
    onProgress?.call(bytes.length, bytes.length);
    return bytes;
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

Future<void> _waitForImage(WidgetTester tester) {
  return _waitUntil(
    tester,
    () => tester
        .widgetList<RawImage>(find.byType(RawImage))
        .any((rawImage) => rawImage.image != null),
    'image did not publish a decoded frame',
  );
}

Future<void> _waitForText(WidgetTester tester, String text) {
  return _waitUntil(
    tester,
    () => find.text(text).evaluate().isNotEmpty,
    'text "$text" did not appear',
  );
}

Future<void> _waitUntil(
  WidgetTester tester,
  bool Function() condition,
  String failure,
) async {
  for (var attempt = 0; attempt < 30; attempt++) {
    if (condition()) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  fail(failure);
}
