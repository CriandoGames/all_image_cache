import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_image_cache/src/data/data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CachedImage identity stress regressions', () {
    testWidgets('100 different sources keep their own fetched bytes', (
      tester,
    ) async {
      final manager = _taggedManager();

      await tester.pumpWidget(
        MaterialApp(
          home: SingleChildScrollView(
            child: Column(
              children: [
                for (var index = 0; index < 100; index++)
                  _taggedImage(index, manager: manager),
              ],
            ),
          ),
        ),
      );
      await _waitForRenderedTags(tester, minimumCount: 100);

      for (var index = 0; index < 100; index++) {
        expect(
          find.text('image-$index'),
          findsOneWidget,
          reason: 'source $index must render only its own bytes',
        );
      }
    });

    testWidgets('reordering A B C D to D C B A updates every reused State', (
      tester,
    ) async {
      final manager = _taggedManager();
      final harnessKey = GlobalKey<_ReorderHarnessState>();

      await tester.pumpWidget(
        MaterialApp(
          home: _ReorderHarness(key: harnessKey, manager: manager),
        ),
      );
      await _waitForRenderedTags(tester, minimumCount: 4);
      expect(_renderedTags(tester), [
        'image-1',
        'image-2',
        'image-3',
        'image-4',
      ]);

      harnessKey.currentState!.reverse();
      const reversedTags = <String>['image-4', 'image-3', 'image-2', 'image-1'];
      await _waitForTagOrder(tester, reversedTags);
      expect(_renderedTags(tester), reversedTags);
    });

    testWidgets('late bytes from old source never replace the new source', (
      tester,
    ) async {
      final fetcher = _ControlledTaggedFetcher();
      final manager = _taggedManager(fetcher: fetcher);
      final sourceA = NetworkImageSource(
        'https://api.example.com/avatar/21.jpg',
      );
      final sourceB = NetworkImageSource(
        'https://api.example.com/avatar/22.jpg',
      );

      await tester.pumpWidget(
        MaterialApp(home: _taggedImageSource(sourceA, manager: manager)),
      );
      await tester.pumpWidget(
        MaterialApp(home: _taggedImageSource(sourceB, manager: manager)),
      );

      fetcher.complete(sourceA, 21);
      await tester.pump();
      await tester.pump();
      expect(find.text('image-21'), findsNothing);

      fetcher.complete(sourceB, 22);
      await _waitForRenderedTags(tester);
      expect(find.text('image-21'), findsNothing);
      expect(find.text('image-22'), findsOneWidget);
    });

    testWidgets('rebuilding a completed cache hit does not flash placeholder', (
      tester,
    ) async {
      final manager = _taggedManager();
      var placeholderBuilds = 0;
      final harnessKey = GlobalKey<_RebuildHarnessState>();

      await tester.pumpWidget(
        MaterialApp(
          home: _RebuildHarness(
            key: harnessKey,
            manager: manager,
            onPlaceholderBuild: () => placeholderBuilds++,
          ),
        ),
      );
      await _waitForRenderedTags(tester);
      final buildsAfterLoad = placeholderBuilds;
      expect(find.text('image-42'), findsOneWidget);

      harnessKey.currentState!.rebuild();
      await tester.pump();

      expect(find.text('image-42'), findsOneWidget);
      expect(placeholderBuilds, buildsAfterLoad);
    });

    testWidgets('scroll disposal and rebuild never show another source bytes', (
      tester,
    ) async {
      final manager = _taggedManager();
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: SizedBox(
            height: 300,
            child: ListView.builder(
              controller: controller,
              itemExtent: 30,
              itemCount: 120,
              itemBuilder: (context, index) {
                return _taggedImage(index, manager: manager);
              },
            ),
          ),
        ),
      );
      await _waitForRenderedTags(tester, minimumCount: 10);
      expect(find.text('image-1'), findsOneWidget);

      controller.jumpTo(84 * 30);
      await _waitForText(tester, 'image-87');
      expect(find.text('image-87'), findsOneWidget);

      controller.jumpTo(0);
      await _waitForText(tester, 'image-1');
      expect(find.text('image-1'), findsOneWidget);
      expect(find.text('image-87'), findsNothing);
    });
  });
}

final _onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAA'
  'AAYAAjCB0C8AAAAASUVORK5CYII=',
);

ImageCacheManager _taggedManager({ImageFetcher? fetcher}) {
  return ImageCacheManager(
    l1: LruMemoryStore(),
    l2: LruMemoryStore(),
    fetchers: [fetcher ?? const _TaggedFetcher()],
    keyGenerator: AllValidationsKeyGenerator(),
  );
}

Widget _taggedImage(int index, {required ImageCacheManager manager}) {
  return _taggedImageSource(
    NetworkImageSource('https://api.example.com/avatar/$index.jpg'),
    manager: manager,
  );
}

Widget _taggedImageSource(
  NetworkImageSource source, {
  required ImageCacheManager manager,
}) {
  return CachedImage(
    source: source,
    manager: manager,
    fadeInDuration: Duration.zero,
    placeholderBuilder: (_) => const SizedBox.shrink(),
    imageBuilder: (context, provider) {
      final memoryImage = provider as MemoryImage;
      return Text('image-${memoryImage.bytes.last}');
    },
  );
}

List<String> _renderedTags(WidgetTester tester) {
  return tester
      .widgetList<Text>(find.byType(Text))
      .map((widget) => widget.data)
      .whereType<String>()
      .where((text) => text.startsWith('image-'))
      .toList();
}

Future<void> _waitForRenderedTags(
  WidgetTester tester, {
  int minimumCount = 1,
}) async {
  for (
    var attempt = 0;
    attempt < 20 && _renderedTags(tester).length < minimumCount;
    attempt++
  ) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pumpAndSettle();
  }
  expect(_renderedTags(tester).length, greaterThanOrEqualTo(minimumCount));
}

Future<void> _waitForText(WidgetTester tester, String text) async {
  for (
    var attempt = 0;
    attempt < 20 && find.text(text).evaluate().isEmpty;
    attempt++
  ) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> _waitForTagOrder(
  WidgetTester tester,
  List<String> expected,
) async {
  for (var attempt = 0; attempt < 20; attempt++) {
    if (_sameStrings(_renderedTags(tester), expected)) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pumpAndSettle();
  }
}

bool _sameStrings(List<String> actual, List<String> expected) {
  if (actual.length != expected.length) return false;
  for (var index = 0; index < actual.length; index++) {
    if (actual[index] != expected[index]) return false;
  }
  return true;
}

class _TaggedFetcher implements ImageFetcher {
  const _TaggedFetcher();

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    final url = (source as NetworkImageSource).url;
    final index = int.parse(url.split('/').last.split('.').first);
    return Uint8List.fromList([..._onePixelPng, index]);
  }
}

class _ControlledTaggedFetcher implements ImageFetcher {
  final _completers = <NetworkImageSource, _TaggedCompleter>{};

  void complete(NetworkImageSource source, int tag) {
    (_completers[source] ??= _TaggedCompleter()).complete(tag);
  }

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) {
    return (_completers[source as NetworkImageSource] ??= _TaggedCompleter())
        .future;
  }
}

class _TaggedCompleter {
  final _completer = Completer<Uint8List>();

  Future<Uint8List> get future => _completer.future;

  void complete(int tag) {
    _completer.complete(Uint8List.fromList([..._onePixelPng, tag]));
  }
}

class _ReorderHarness extends StatefulWidget {
  const _ReorderHarness({super.key, required this.manager});

  final ImageCacheManager manager;

  @override
  State<_ReorderHarness> createState() => _ReorderHarnessState();
}

class _ReorderHarnessState extends State<_ReorderHarness> {
  var _indexes = <int>[1, 2, 3, 4];

  void reverse() {
    setState(() {
      _indexes = _indexes.reversed.toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final index in _indexes)
          _taggedImage(index, manager: widget.manager),
      ],
    );
  }
}

class _RebuildHarness extends StatefulWidget {
  const _RebuildHarness({
    super.key,
    required this.manager,
    required this.onPlaceholderBuild,
  });

  final ImageCacheManager manager;
  final VoidCallback onPlaceholderBuild;

  @override
  State<_RebuildHarness> createState() => _RebuildHarnessState();
}

class _RebuildHarnessState extends State<_RebuildHarness> {
  void rebuild() => setState(() {});

  @override
  Widget build(BuildContext context) {
    return CachedImage.network(
      'https://api.example.com/avatar/42.jpg',
      manager: widget.manager,
      fadeInDuration: Duration.zero,
      placeholderBuilder: (context) {
        widget.onPlaceholderBuild();
        return const SizedBox.shrink();
      },
      imageBuilder: (context, provider) {
        final memoryImage = provider as MemoryImage;
        return Text('image-${memoryImage.bytes.last}');
      },
    );
  }
}
