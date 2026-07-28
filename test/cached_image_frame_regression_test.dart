import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_image_cache/src/data/data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';

late final _ControlledCodecBinding _binding;

final _onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAA'
  'AAYAAjCB0C8AAAAASUVORK5CYII=',
);

final _sampleSvg = Uint8List.fromList(
  utf8.encode(
    '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24">'
    '<rect width="24" height="24" fill="#009688"/>'
    '</svg>',
  ),
);

void main() {
  _binding = _ControlledCodecBinding();

  setUp(() {
    _binding.codecGate = null;
    _binding.imageCache.clear();
    _binding.imageCache.clearLiveImages();
  });

  tearDown(() {
    final gate = _binding.codecGate;
    if (gate != null && !gate.isCompleted) {
      gate.complete();
    }
    _binding.codecGate = null;
    _binding.imageCache.clear();
    _binding.imageCache.clearLiveImages();
  });

  testWidgets(
    'raster fade starts only after the decoder publishes the first frame',
    (tester) async {
      const fadeDuration = Duration(milliseconds: 300);
      const placeholderKey = ValueKey('decode-placeholder');
      final fetchCompleter = Completer<Uint8List>();
      final codecGate = Completer<void>();
      _binding.codecGate = codecGate;
      final manager = _networkManager(
        _ControlledFetcher(fetchCompleter.future),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: CachedImage.network(
            'https://api.example.com/avatar/frame.png',
            manager: manager,
            fadeInDuration: fadeDuration,
            placeholderBuilder: (_) =>
                const ColoredBox(key: placeholderKey, color: Color(0xFFCCCCCC)),
          ),
        ),
      );
      await tester.pump(fadeDuration);
      expect(find.byKey(placeholderKey), findsOneWidget);

      fetchCompleter.complete(_onePixelPng);
      await _pumpUntil(tester, () => find.byType(Image).evaluate().isNotEmpty);

      // Bytes are resolved and Image has started decoding, but the codec is
      // deliberately blocked. The placeholder must not fade away yet.
      await tester.pump(fadeDuration + const Duration(milliseconds: 1));
      expect(find.byKey(placeholderKey), findsOneWidget);
      expect(_hasDecodedRawImage(tester), isFalse);

      codecGate.complete();
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await _pumpUntil(tester, () => _hasDecodedRawImage(tester));

      // The frame has just arrived: crossfade starts now, with no empty gap.
      expect(find.byKey(placeholderKey), findsOneWidget);
      expect(_hasDecodedRawImage(tester), isTrue);

      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(placeholderKey), findsOneWidget);
      expect(_hasDecodedRawImage(tester), isTrue);

      await tester.pump(const Duration(milliseconds: 301));
      expect(find.byKey(placeholderKey), findsNothing);
      expect(_hasDecodedRawImage(tester), isTrue);
    },
  );

  testWidgets(
    'imageBuilder Container is revealed only after its provider first frame',
    (tester) async {
      const placeholderKey = ValueKey('container-placeholder');
      const containerKey = ValueKey('decorated-container');
      final fetchCompleter = Completer<Uint8List>();
      final codecGate = Completer<void>();
      _binding.codecGate = codecGate;
      final manager = _networkManager(
        _ControlledFetcher(fetchCompleter.future),
      );
      var imageBuilderCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: CachedImage.network(
            'https://api.example.com/avatar/container.png',
            manager: manager,
            fadeInDuration: const Duration(milliseconds: 200),
            fadeOutDuration: const Duration(milliseconds: 450),
            fadeInCurve: Curves.easeIn,
            fadeOutCurve: Curves.easeOut,
            placeholderBuilder: (_) => const SizedBox(key: placeholderKey),
            imageBuilder: (context, provider) {
              imageBuilderCalls++;
              return Container(
                key: containerKey,
                decoration: BoxDecoration(
                  image: DecorationImage(image: provider),
                ),
              );
            },
          ),
        ),
      );
      fetchCompleter.complete(_onePixelPng);
      await _pumpUntil(tester, () => find.byType(Image).evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 500));

      expect(imageBuilderCalls, 0);
      expect(find.byKey(placeholderKey), findsOneWidget);
      expect(find.byKey(containerKey), findsNothing);

      codecGate.complete();
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await _pumpUntil(
        tester,
        () => find.byKey(containerKey).evaluate().isNotEmpty,
      );

      expect(imageBuilderCalls, greaterThan(0));
      expect(find.byKey(placeholderKey), findsOneWidget);
      expect(find.byKey(containerKey), findsOneWidget);

      final fades = tester
          .widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity))
          .toList();
      expect(fades, hasLength(2));
      expect(
        fades.map((fade) => fade.duration),
        containsAll(const [
          Duration(milliseconds: 200),
          Duration(milliseconds: 450),
        ]),
      );
    },
  );

  testWidgets('visual state keys include the current raster source', (
    tester,
  ) async {
    final sourceA = NetworkImageSource('https://api.example.com/avatar/a.png');
    final sourceB = NetworkImageSource('https://api.example.com/avatar/b.png');
    final fetcher = _PerSourceControlledFetcher();
    final manager = _networkManager(fetcher);

    await tester.pumpWidget(
      MaterialApp(
        home: CachedImage(
          source: sourceA,
          manager: manager,
          fadeInDuration: Duration.zero,
        ),
      ),
    );
    fetcher.complete(sourceA, _onePixelPng);
    await _pumpUntil(tester, () => find.byType(Image).evaluate().isNotEmpty);
    await _waitForNativeDecode(tester);

    final sourceAKey = ValueKey<(String, ImageSource)>(('image', sourceA));
    expect(find.byKey(sourceAKey), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: CachedImage(
          source: sourceB,
          manager: manager,
          fadeInDuration: Duration.zero,
        ),
      ),
    );

    expect(
      find.byKey(ValueKey<(String, ImageSource)>(('placeholder', sourceB))),
      findsOneWidget,
    );
    expect(find.byKey(sourceAKey), findsNothing);

    fetcher.complete(sourceB, _onePixelPng);
    await _waitForNativeDecode(tester);
    expect(
      find.byKey(ValueKey<(String, ImageSource)>(('image', sourceB))),
      findsOneWidget,
    );
  });

  testWidgets('SVG is prevalidated before its renderer is mounted', (
    tester,
  ) async {
    final manager = _bytesManager();

    await tester.pumpWidget(
      MaterialApp(
        home: CachedSvgImage.memory(
          _sampleSvg,
          uniqueKey: 'svg-ready-gate',
          manager: manager,
        ),
      ),
    );
    await tester.pump();
    await _pumpUntil(
      tester,
      () => find.byType(SvgPicture).evaluate().isNotEmpty,
    );

    final picture = tester.widget<SvgPicture>(find.byType(SvgPicture));

    // The loader is mounted only after the same loader successfully completes
    // vg.loadPicture, which keeps the fade tied to valid parsed content while
    // remaining compatible with flutter_svg 2.0.x.
    expect(picture.bytesLoader, isA<SvgBytesLoader>());
  });

  testWidgets('SVG crossfade starts when flutter_svg reports painted content', (
    tester,
  ) async {
    const placeholderKey = ValueKey('svg-parse-placeholder');
    final source = BytesImageSource(
      _sampleSvg,
      uniqueKey: 'svg-semantic-ready',
    );
    final manager = _bytesManager();
    final svgKey = ValueKey<(String, ImageSource)>(('svg', source));

    await tester.pumpWidget(
      MaterialApp(
        home: CachedSvgImage(
          source: source,
          manager: manager,
          fadeInDuration: const Duration(milliseconds: 200),
          placeholderBuilder: (_) => const SizedBox(key: placeholderKey),
        ),
      ),
    );
    expect(find.byKey(placeholderKey), findsOneWidget);

    await _pumpUntil(tester, () => find.byKey(svgKey).evaluate().isNotEmpty);

    expect(find.byKey(svgKey), findsOneWidget);
    expect(find.byKey(placeholderKey), findsOneWidget);
    expect(find.byType(AnimatedOpacity), findsNWidgets(2));

    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(svgKey), findsOneWidget);
    expect(find.byKey(placeholderKey), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 201));
    await tester.pump(const Duration(milliseconds: 201));
    expect(find.byKey(svgKey), findsOneWidget);
    expect(find.byKey(placeholderKey), findsNothing);
  });

  test(
    'providers with different managers are different Flutter cache keys',
    () {
      final source = NetworkImageSource('https://api.example.com/avatar.png');
      final managerA = _networkManager(_StaticFetcher(_onePixelPng));
      final managerB = _networkManager(_StaticFetcher(_onePixelPng));

      final providerA = CachedImageProvider(source, manager: managerA);
      final providerB = CachedImageProvider(source, manager: managerB);

      expect(providerA, isNot(providerB));
      expect(providerA.hashCode, isNot(providerB.hashCode));
    },
  );
}

ImageCacheManager _networkManager(ImageFetcher fetcher) {
  return ImageCacheManager(
    l1: LruMemoryStore(),
    l2: LruMemoryStore(),
    fetchers: [fetcher],
    keyGenerator: ValidationKeyGenerator(),
  );
}

ImageCacheManager _bytesManager() {
  return ImageCacheManager(
    l1: LruMemoryStore(),
    l2: LruMemoryStore(),
    fetchers: const [BytesPassthroughFetcher()],
    keyGenerator: ValidationKeyGenerator(),
  );
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() condition) async {
  for (var attempt = 0; attempt < 20 && !condition(); attempt++) {
    await tester.pump();
  }
  expect(condition(), isTrue, reason: 'condition was not reached after pumps');
}

bool _hasDecodedRawImage(WidgetTester tester) {
  return tester
      .widgetList<RawImage>(find.byType(RawImage))
      .any((widget) => widget.image != null);
}

Future<void> _waitForNativeDecode(WidgetTester tester) async {
  for (var attempt = 0;
      attempt < 10 && !_hasDecodedRawImage(tester);
      attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  expect(_hasDecodedRawImage(tester), isTrue);
}

class _ControlledCodecBinding extends AutomatedTestWidgetsFlutterBinding {
  Completer<void>? codecGate;

  @override
  Future<ui.Codec> instantiateImageCodecWithSize(
    ui.ImmutableBuffer buffer, {
    ui.TargetImageSizeCallback? getTargetSize,
  }) async {
    final gate = codecGate;
    if (gate != null) {
      await gate.future;
    }
    return super.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: getTargetSize,
    );
  }
}

class _ControlledFetcher implements ImageFetcher {
  const _ControlledFetcher(this.result);

  final Future<Uint8List> result;

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) {
    return result;
  }
}

class _PerSourceControlledFetcher implements ImageFetcher {
  final _completers = <NetworkImageSource, Completer<Uint8List>>{};

  void complete(NetworkImageSource source, Uint8List bytes) {
    (_completers[source] ??= Completer<Uint8List>()).complete(bytes);
  }

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) {
    final networkSource = source as NetworkImageSource;
    return (_completers[networkSource] ??= Completer<Uint8List>()).future;
  }
}

class _StaticFetcher implements ImageFetcher {
  const _StaticFetcher(this.bytes);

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
