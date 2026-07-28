import 'dart:convert';
import 'dart:typed_data';

import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_image_cache/src/data/data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';

ImageCacheManager _bytesOnlyManager() {
  return ImageCacheManager(
    l1: LruMemoryStore(),
    l2: LruMemoryStore(),
    fetchers: const [BytesPassthroughFetcher()],
    keyGenerator: ValidationKeyGenerator(),
  );
}

/// 1x1 PNG transparente válido (mesmo usado no teste do compressor), pra
/// `Image`/`MemoryImage` conseguir decodificar de verdade no teste.
final _onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAA'
  'AAYAAjCB0C8AAAAASUVORK5CYII=',
);

final _sampleSvg = utf8.encode(
  '<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24">'
  '<rect width="24" height="24" fill="#009688"/>'
  '</svg>',
);

void main() {
  group('CachedImage', () {
    testWidgets('mostra placeholder e depois a imagem', (tester) async {
      final manager = _bytesOnlyManager();
      const key = ValueKey('img');

      await tester.pumpWidget(
        MaterialApp(
          home: CachedImage.memory(
            _onePixelPng,
            uniqueKey: 'k1',
            manager: manager,
            width: 40,
            height: 40,
            fadeInDuration: Duration.zero,
            placeholderBuilder: (_) =>
                const ColoredBox(key: key, color: Color(0xFFCCCCCC)),
          ),
        ),
      );

      // Primeiro frame: ainda é o placeholder (future não resolveu).
      expect(find.byKey(key), findsOneWidget);

      await _waitFor(tester, () => find.byKey(key).evaluate().isEmpty);

      // Depois de resolver: a imagem está lá, o placeholder sumiu.
      expect(find.byKey(key), findsNothing);
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('mostra errorBuilder quando o fetch falha', (tester) async {
      final manager = ImageCacheManager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetchers: const [], // nenhum fetcher -> sempre falha
        keyGenerator: ValidationKeyGenerator(),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: CachedImage.network(
            'https://x.com/a.png',
            manager: manager,
            fadeInDuration: Duration.zero,
            errorBuilder: (context, error) => const Text('deu erro'),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('deu erro'), findsOneWidget);
    });

    testWidgets('mostra errorBuilder quando os bytes raster sao invalidos', (
      tester,
    ) async {
      final manager = _bytesOnlyManager();

      await tester.pumpWidget(
        MaterialApp(
          home: CachedImage.memory(
            Uint8List.fromList([1, 2, 3]),
            uniqueKey: 'invalid-raster',
            manager: manager,
            fadeInDuration: Duration.zero,
            errorBuilder: (context, error) => const Text('decode falhou'),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('decode falhou'), findsOneWidget);
    });

    testWidgets('com fade aguarda frame e monta crossfade implicito', (
      tester,
    ) async {
      final manager = _bytesOnlyManager();
      const placeholderKey = ValueKey('fade-placeholder');

      await tester.pumpWidget(
        MaterialApp(
          home: CachedImage.memory(
            _onePixelPng,
            uniqueKey: 'k2',
            manager: manager,
            fadeInDuration: const Duration(milliseconds: 200),
            placeholderBuilder: (_) => const SizedBox(key: placeholderKey),
          ),
        ),
      );

      expect(find.byKey(placeholderKey), findsOneWidget);
      expect(find.byType(AnimatedOpacity), findsNothing);

      await _waitFor(
        tester,
        () => find.byType(AnimatedOpacity).evaluate().length == 2,
      );

      expect(find.byKey(placeholderKey), findsOneWidget);
      final fades = tester.widgetList<AnimatedOpacity>(
        find.byType(AnimatedOpacity),
      );
      expect(
        fades.map((fade) => fade.duration),
        everyElement(const Duration(milliseconds: 200)),
      );
    });

    testWidgets(
      'repassa cacheWidth/cacheHeight para reduzir decode em memoria',
      (tester) async {
        final manager = _bytesOnlyManager();

        await tester.pumpWidget(
          MaterialApp(
            home: CachedImage.memory(
              _onePixelPng,
              uniqueKey: 'resized',
              manager: manager,
              cacheWidth: 32,
              cacheHeight: 24,
              fadeInDuration: Duration.zero,
            ),
          ),
        );

        await tester.pumpAndSettle();

        final image = tester.widget<Image>(find.byType(Image));
        expect(image.image, isA<ResizeImage>());
      },
    );
  });

  group('CachedSvgImage', () {
    testWidgets('mostra placeholder e depois renderiza SVG', (tester) async {
      final manager = _bytesOnlyManager();
      const key = ValueKey('svg-placeholder');

      await tester.pumpWidget(
        MaterialApp(
          home: CachedSvgImage.memory(
            Uint8List.fromList(_sampleSvg),
            uniqueKey: 'svg-1',
            manager: manager,
            width: 40,
            height: 40,
            fadeInDuration: Duration.zero,
            placeholderBuilder: (_) =>
                const ColoredBox(key: key, color: Color(0xFFCCCCCC)),
          ),
        ),
      );

      expect(find.byKey(key), findsOneWidget);

      await tester.pumpAndSettle();

      expect(find.byKey(key), findsNothing);
      expect(find.byType(SvgPicture), findsOneWidget);
    });

    testWidgets('mostra errorBuilder quando o fetch SVG falha', (tester) async {
      final manager = ImageCacheManager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetchers: const [],
        keyGenerator: ValidationKeyGenerator(),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: CachedSvgImage.network(
            'https://x.com/a.svg',
            manager: manager,
            fadeInDuration: Duration.zero,
            errorBuilder: (context, error) => const Text('svg deu erro'),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('svg deu erro'), findsOneWidget);
    });

    testWidgets('mostra errorBuilder quando os bytes SVG sao invalidos', (
      tester,
    ) async {
      final manager = _bytesOnlyManager();

      await tester.pumpWidget(
        MaterialApp(
          home: CachedSvgImage.memory(
            Uint8List.fromList(utf8.encode('<svg><path')),
            uniqueKey: 'invalid-svg',
            manager: manager,
            fadeInDuration: Duration.zero,
            errorBuilder: (context, error) => const Text('svg invalido'),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('svg invalido'), findsOneWidget);
    });

    testWidgets('svgBuilder customizado controla bytes sem parser padrao', (
      tester,
    ) async {
      final manager = _bytesOnlyManager();

      await tester.pumpWidget(
        MaterialApp(
          home: CachedSvgImage.memory(
            Uint8List.fromList([1, 2, 3]),
            uniqueKey: 'custom-svg-renderer',
            manager: manager,
            fadeInDuration: Duration.zero,
            svgBuilder: (context, bytes) => Text('custom ${bytes.length}'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('custom 3'), findsOneWidget);
      expect(find.byType(SvgPicture), findsNothing);
    });
  });

  group('CachedImageProvider', () {
    testWidgets('propaga erro de decode para Image.errorBuilder', (
      tester,
    ) async {
      final manager = _bytesOnlyManager();

      await tester.pumpWidget(
        MaterialApp(
          home: Image(
            image: CachedImageProvider(
              BytesImageSource(
                Uint8List.fromList([1, 2, 3]),
                uniqueKey: 'invalid-provider',
              ),
              manager: manager,
            ),
            errorBuilder: (context, error, stackTrace) {
              return const Text('provider decode falhou');
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('provider decode falhou'), findsOneWidget);
    });
  });
}

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  for (var attempt = 0; attempt < 20 && !condition(); attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }
  expect(condition(), isTrue);
}
