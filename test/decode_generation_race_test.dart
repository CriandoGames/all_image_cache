import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_image_cache/src/data/data.dart';
import 'package:all_image_cache/src/engine/image_cache_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';

late final _ControlledDecodeBinding _binding;

final _validV2Bytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAA'
  'AAYAAjCB0C8AAAAASUVORK5CYII=',
);

void main() {
  _binding = _ControlledDecodeBinding();

  setUp(() {
    _binding.resetDecodeControl();
    _binding.imageCache.clear();
    _binding.imageCache.clearLiveImages();
  });

  tearDown(() {
    _binding.releaseDecode();
    _binding.imageCache.clear();
    _binding.imageCache.clearLiveImages();
  });

  group('decode failure versus newer cache content', () {
    testWidgets(
      'old CachedImageProvider decode failure does not evict newer putSourceBytes',
      (tester) async {
        final fixture = _Fixture(
          fetcher: _SequenceFetcher([
            Uint8List.fromList([1, 2, 3]),
          ]),
        );

        await tester.pumpWidget(
          _providerImage(
            fixture.source,
            fixture.manager,
            errorText: 'old-decode-failed',
          ),
        );
        await _pumpUntil(tester, () => _binding.decodeStarted.isCompleted);

        await fixture.manager.putSourceBytes(fixture.source, _validV2Bytes);
        await fixture.expectLayers(_validV2Bytes);

        _binding.releaseDecode();
        await _pumpUntil(
          tester,
          () => find.text('old-decode-failed').evaluate().isNotEmpty,
        );

        await fixture.expectLayers(_validV2Bytes);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          _providerImage(fixture.source, fixture.manager),
        );
        await _pumpUntil(tester, () => _hasDecodedImage(tester));

        expect(fixture.fetcher.callCount, 1);
      },
    );

    testWidgets(
      'old CachedImageProvider decode failure does not evict newer refresh',
      (tester) async {
        final fixture = _Fixture(
          fetcher: _SequenceFetcher([
            Uint8List.fromList([4, 5, 6]),
            _validV2Bytes,
          ]),
        );

        await tester.pumpWidget(
          _providerImage(
            fixture.source,
            fixture.manager,
            errorText: 'old-refresh-decode-failed',
          ),
        );
        await _pumpUntil(tester, () => _binding.decodeStarted.isCompleted);

        expect(await fixture.manager.refresh(fixture.source), _validV2Bytes);
        await fixture.expectLayers(_validV2Bytes);

        _binding.releaseDecode();
        await _pumpUntil(
          tester,
          () => find.text('old-refresh-decode-failed').evaluate().isNotEmpty,
        );

        await fixture.expectLayers(_validV2Bytes);
        expect(await fixture.manager.getBytes(fixture.source), _validV2Bytes);
        expect(fixture.fetcher.callCount, 2);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          _providerImage(fixture.source, fixture.manager),
        );
        await _pumpUntil(tester, () => _hasDecodedImage(tester));
        expect(fixture.fetcher.callCount, 2);
      },
    );

    testWidgets(
      'old CachedImage errorBuilder does not evict newer putSourceBytes',
      (tester) async {
        final fixture = _Fixture(
          fetcher: _SequenceFetcher([
            Uint8List.fromList([7, 8, 9]),
          ]),
        );

        await tester.pumpWidget(
          _cachedImage(fixture.source, fixture.manager, key: 'cached-image-v1'),
        );
        await _pumpUntil(tester, () => _binding.decodeStarted.isCompleted);

        await fixture.manager.putSourceBytes(fixture.source, _validV2Bytes);
        await fixture.expectLayers(_validV2Bytes);

        _binding.releaseDecode();
        await _pumpUntil(
          tester,
          () => find.text('cached-image-error').evaluate().isNotEmpty,
        );
        await fixture.expectLayers(_validV2Bytes);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          _cachedImage(fixture.source, fixture.manager, key: 'cached-image-v2'),
        );
        await _pumpUntil(tester, () => _hasDecodedImage(tester));
        expect(fixture.fetcher.callCount, 1);
      },
    );

    testWidgets(
      'old CachedSvgImage validation does not evict newer putSourceBytes',
      (tester) async {
        final invalidV1 = Uint8List.fromList(
          utf8.encode('<svg xmlns="http://www.w3.org/2000/svg"><broken></svg>'),
        );
        final validV2 = Uint8List.fromList(
          utf8.encode(
            '<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1">'
            '<rect width="1" height="1" fill="#00ff00"/>'
            '</svg>',
          ),
        );
        final fetchRelease = Completer<void>();
        final fetcher = _SequenceFetcher(
          [invalidV1],
          release: fetchRelease.future,
        );
        final fixture = _Fixture(fetcher: fetcher);

        await tester.pumpWidget(
          _cachedSvg(fixture.source, fixture.manager, key: 'cached-svg-v1'),
        );
        await _pumpUntil(tester, () => fetcher.fetchStarted.isCompleted);

        await fixture.manager.putSourceBytes(fixture.source, validV2);
        await fixture.expectLayers(validV2);

        fetchRelease.complete();
        await _pumpUntil(
          tester,
          () => find.text('cached-svg-error').evaluate().isNotEmpty,
        );
        await fixture.expectLayers(validV2);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          _cachedSvg(fixture.source, fixture.manager, key: 'cached-svg-v2'),
        );
        await _pumpUntil(
          tester,
          () =>
              find.byType(SvgPicture).evaluate().isNotEmpty &&
              find.text('cached-svg-error').evaluate().isEmpty,
        );
        expect(fixture.fetcher.callCount, 1);
      },
    );
  });

  group('conditional decode eviction', () {
    test(
      'current invalid content is evicted and the next request refetches',
      () async {
        final invalidV1 = Uint8List.fromList([10, 11, 12]);
        final fixture = _Fixture(
          fetcher: _SequenceFetcher([invalidV1, _validV2Bytes]),
        );

        final failedBytes = await fixture.manager.getBytes(fixture.source);
        expect(
          await fixture.manager.evictSourceIfCurrent(
            fixture.source,
            failedBytes: failedBytes,
          ),
          isTrue,
        );
        await fixture.expectLayers(null);

        expect(await fixture.manager.getBytes(fixture.source), _validV2Bytes);
        expect(fixture.fetcher.callCount, 2);
      },
    );

    test('V1 failure after put V2 and put V3 preserves V3', () async {
      final v1 = Uint8List.fromList([1]);
      final v2 = Uint8List.fromList([2]);
      final v3 = Uint8List.fromList([3]);
      final fixture = _Fixture(fetcher: _SequenceFetcher([v1]));
      final failedBytes = await fixture.manager.getBytes(fixture.source);

      await fixture.manager.putSourceBytes(fixture.source, v2);
      await fixture.manager.putSourceBytes(fixture.source, v3);
      expect(
        await fixture.manager.evictSourceIfCurrent(
          fixture.source,
          failedBytes: failedBytes,
        ),
        isFalse,
      );

      await fixture.expectLayers(v3);
    });

    test('two old V1 failures preserve V2', () async {
      final v1 = Uint8List.fromList([21]);
      final v2 = Uint8List.fromList([22]);
      final fixture = _Fixture(fetcher: _SequenceFetcher([v1]));
      final failedBytes = await fixture.manager.getBytes(fixture.source);
      final firstGate = Completer<void>();
      final secondGate = Completer<void>();
      final firstFailure = _failAfter(
        firstGate,
        fixture.manager,
        fixture.source,
        failedBytes,
      );
      final secondFailure = _failAfter(
        secondGate,
        fixture.manager,
        fixture.source,
        failedBytes,
      );

      await fixture.manager.putSourceBytes(fixture.source, v2);
      secondGate.complete();
      firstGate.complete();

      expect(await Future.wait([firstFailure, secondFailure]), [false, false]);
      await fixture.expectLayers(v2);
    });

    test(
      'deterministic multi-source stress preserves source isolation',
      () async {
        final sources = List.generate(
          5,
          (index) =>
              NetworkImageSource('https://example.test/stress-$index.png'),
        );
        final v1BySource = <ImageSource, Uint8List>{
          for (var index = 0; index < sources.length; index++)
            sources[index]: Uint8List.fromList([index, 1]),
        };
        final v2BySource = <ImageSource, Uint8List>{
          for (var index = 0; index < sources.length; index++)
            sources[index]: Uint8List.fromList([index, 2]),
        };
        final fetcher = _PerSourceSequenceFetcher({
          for (final source in sources)
            source: [v1BySource[source]!, v2BySource[source]!],
        });
        final keyGenerator = ValidationKeyGenerator();
        final l1 = LruMemoryStore();
        final l2 = LruMemoryStore();
        final manager = ImageCacheManager(
          l1: l1,
          l2: l2,
          fetchers: [fetcher],
          keyGenerator: keyGenerator,
        );
        final failedBytes = await Future.wait(sources.map(manager.getBytes));
        final gates = List.generate(5, (_) => Completer<void>());
        final failures = List.generate(
          5,
          (index) => _failAfter(
            gates[index],
            manager,
            sources[index],
            failedBytes[index],
          ),
        );

        await manager.putSourceBytes(sources[0], v2BySource[sources[0]]!);
        await manager.putSourceBytes(sources[1], v2BySource[sources[1]]!);
        expect(await manager.refresh(sources[2]), v2BySource[sources[2]]);
        expect(await manager.refresh(sources[3]), v2BySource[sources[3]]);

        for (final index in [3, 1, 4, 0, 2]) {
          gates[index].complete();
        }
        expect(await Future.wait(failures), [false, false, false, false, true]);

        for (var index = 0; index < 4; index++) {
          final key = keyGenerator.generate(sources[index]);
          expect((await l1.read(key))!.bytes, v2BySource[sources[index]]);
          expect((await l2.read(key))!.bytes, v2BySource[sources[index]]);
        }
        final unchangedKey = keyGenerator.generate(sources[4]);
        expect(await l1.read(unchangedKey), isNull);
        expect(await l2.read(unchangedKey), isNull);
        expect(await manager.getBytes(sources[4]), v2BySource[sources[4]]);

        for (final source in sources) {
          expect(await manager.getBytes(source), v2BySource[source]);
        }
        expect(fetcher.callCounts, {
          sources[0]: 1,
          sources[1]: 1,
          sources[2]: 2,
          sources[3]: 2,
          sources[4]: 2,
        });
      },
    );
  });
}

Widget _providerImage(
  ImageSource source,
  ImageCacheManager manager, {
  String? errorText,
}) {
  return MaterialApp(
    home: Image(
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
  return MaterialApp(
    home: CachedImage(
      key: ValueKey<String>(key),
      source: source,
      manager: manager,
      fadeInDuration: Duration.zero,
      errorBuilder: (context, error) => const Text('cached-image-error'),
    ),
  );
}

Widget _cachedSvg(
  ImageSource source,
  ImageCacheManager manager, {
  required String key,
}) {
  return MaterialApp(
    home: CachedSvgImage(
      key: ValueKey<String>(key),
      source: source,
      manager: manager,
      fadeInDuration: Duration.zero,
      errorBuilder: (context, error) => const Text('cached-svg-error'),
    ),
  );
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() condition) async {
  for (var attempt = 0; attempt < 30 && !condition(); attempt++) {
    await tester.pump();
    await tester.runAsync(() => Future<void>(() {}));
  }
  expect(condition(), isTrue, reason: 'condition was not reached after pumps');
}

bool _hasDecodedImage(WidgetTester tester) {
  return tester
      .widgetList<RawImage>(find.byType(RawImage))
      .any((image) => image.image != null);
}

Future<bool> _failAfter(
  Completer<void> gate,
  ImageCacheManager manager,
  ImageSource source,
  Uint8List failedBytes,
) async {
  await gate.future;
  return manager.evictSourceIfCurrent(source, failedBytes: failedBytes);
}

class _Fixture {
  _Fixture({required this.fetcher})
      : source = NetworkImageSource('https://example.test/avatar.png'),
        keyGenerator = ValidationKeyGenerator(),
        l1 = LruMemoryStore(),
        l2 = LruMemoryStore() {
    manager = ImageCacheManager(
      l1: l1,
      l2: l2,
      fetchers: [fetcher],
      keyGenerator: keyGenerator,
    );
  }

  final NetworkImageSource source;
  final ValidationKeyGenerator keyGenerator;
  final LruMemoryStore l1;
  final LruMemoryStore l2;
  final _SequenceFetcher fetcher;
  late final ImageCacheManager manager;

  Future<void> expectLayers(Uint8List? expected) async {
    final key = keyGenerator.generate(source);
    if (expected == null) {
      expect(await l1.read(key), isNull);
      expect(await l2.read(key), isNull);
      return;
    }
    expect((await l1.read(key))!.bytes, expected);
    expect((await l2.read(key))!.bytes, expected);
  }
}

class _ControlledDecodeBinding extends AutomatedTestWidgetsFlutterBinding {
  Completer<void> decodeStarted = Completer<void>();
  Completer<void> _decodeRelease = Completer<void>();

  void resetDecodeControl() {
    decodeStarted = Completer<void>();
    _decodeRelease = Completer<void>();
  }

  void releaseDecode() {
    if (!_decodeRelease.isCompleted) {
      _decodeRelease.complete();
    }
  }

  @override
  Future<ui.Codec> instantiateImageCodecWithSize(
    ui.ImmutableBuffer buffer, {
    ui.TargetImageSizeCallback? getTargetSize,
  }) async {
    if (!decodeStarted.isCompleted) {
      decodeStarted.complete();
    }
    await _decodeRelease.future;
    return super.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: getTargetSize,
    );
  }
}

class _SequenceFetcher implements ImageFetcher {
  _SequenceFetcher(this.results, {this.release});

  final List<Uint8List> results;
  final Future<void>? release;
  final Completer<void> fetchStarted = Completer<void>();
  int callCount = 0;

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    if (!fetchStarted.isCompleted) {
      fetchStarted.complete();
    }
    await release;
    final result = results[callCount++];
    onProgress?.call(result.length, result.length);
    return result;
  }
}

class _PerSourceSequenceFetcher implements ImageFetcher {
  _PerSourceSequenceFetcher(this.results);

  final Map<ImageSource, List<Uint8List>> results;
  final Map<ImageSource, int> callCounts = {};

  @override
  bool canFetch(ImageSource source) => results.containsKey(source);

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    final callCount = callCounts[source] ?? 0;
    callCounts[source] = callCount + 1;
    final result = results[source]![callCount];
    onProgress?.call(result.length, result.length);
    return result;
  }
}
