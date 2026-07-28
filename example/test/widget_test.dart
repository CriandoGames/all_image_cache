import 'dart:convert';
import 'dart:typed_data';

import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_image_cache_example/controllers/cache_example_controller.dart';
import 'package:all_image_cache_example/main.dart';
import 'package:all_observer/all_observer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    ObserverConfig.strictMode = true;
  });

  tearDown(ObserverConfig.reset);

  test(
    'controller updates its observable status through intent methods',
    () async {
      final manager = ImageCacheManager(
        l1: _MemoryStore(),
        l2: _MemoryStore(),
        fetchers: const [_ExampleFetcher()],
        keyGenerator: _ExampleKeyGenerator(),
      );
      final controller = CacheExampleController(
        manager: manager,
        directLoadBytes: _onePixelPng,
      );
      addTearDown(controller.dispose);

      expect(controller.status.value, CacheExampleController.initialStatus);

      await controller.loadDirectly();
      expect(controller.status.value, contains('Loaded'));

      await controller.clearCache();
      expect(controller.status.value, contains('Cache cleared'));
    },
  );

  testWidgets('example renders and direct manager usage updates stats', (
    tester,
  ) async {
    final manager = ImageCacheManager(
      l1: _MemoryStore(),
      l2: _MemoryStore(),
      fetchers: const [_ExampleFetcher()],
      keyGenerator: _ExampleKeyGenerator(),
    );

    await tester.pumpWidget(ExampleApp(manager: manager));
    await tester.pump();

    expect(find.text('all_image_cache'), findsOneWidget);
    expect(find.text('CachedImage.memory'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('CachedImage.network'), 120);
    expect(find.text('CachedImage.network'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('CachedSvgImage.memory'), 120);
    expect(find.text('CachedSvgImage.memory'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('CachedImageProvider'), 120);
    expect(find.text('CachedImageProvider'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Direct manager API'), 120);
    expect(find.text('Direct manager API'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('direct-load-button')));
    await _pumpUntil(
      tester,
      () => find.textContaining('Loaded').evaluate().isNotEmpty,
    );

    expect(find.byKey(const ValueKey('cache-status')), findsOneWidget);
    expect(find.textContaining('Loaded'), findsOneWidget);
    expect(find.textContaining('Disk cache:'), findsOneWidget);
  });

  testWidgets('example clear cache button clears the injected manager', (
    tester,
  ) async {
    final manager = ImageCacheManager(
      l1: _MemoryStore(),
      l2: _MemoryStore(),
      fetchers: const [_ExampleFetcher()],
      keyGenerator: _ExampleKeyGenerator(),
    );

    await manager.putBytes('seed', Uint8List.fromList([1, 2, 3]));

    await tester.pumpWidget(ExampleApp(manager: manager));
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('clear-cache-button')),
      120,
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('clear-cache-button')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('clear-cache-button')));
    await _pumpUntil(
      tester,
      () => find.textContaining('Cache cleared').evaluate().isNotEmpty,
    );

    expect(find.textContaining('Cache cleared'), findsOneWidget);
    expect((await manager.l2Stats()).entryCount, 0);
  });
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() condition) async {
  for (var attempt = 0; attempt < 20 && !condition(); attempt++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(condition(), isTrue);
}

class _ExampleFetcher implements ImageFetcher {
  const _ExampleFetcher();

  @override
  bool canFetch(ImageSource source) {
    return source is BytesImageSource || source is NetworkImageSource;
  }

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    final bytes = switch (source) {
      BytesImageSource(:final bytes) => bytes,
      NetworkImageSource() => _onePixelPng,
      FileImageSource() => throw UnsupportedError(
        'File sources are not used here.',
      ),
    };
    onProgress?.call(bytes.length, bytes.length);
    return bytes;
  }
}

class _ExampleKeyGenerator implements CacheKeyGenerator {
  @override
  String generate(ImageSource source) {
    return switch (source) {
      NetworkImageSource(:final url) => 'network:$url',
      FileImageSource(:final path) => 'file:$path',
      BytesImageSource(:final uniqueKey) => 'bytes:$uniqueKey',
    };
  }
}

class _MemoryStore implements ImageCacheStore {
  final Map<String, CachedImageData> _entries = {};

  @override
  Future<void> clear() async {
    _entries.clear();
  }

  @override
  Future<void> delete(String key) async {
    _entries.remove(key);
  }

  @override
  Future<List<CacheEntryMeta>> entries() async {
    return _entries.values.map((entry) => entry.meta).toList();
  }

  @override
  Future<CachedImageData?> read(String key) async {
    return _entries[key];
  }

  @override
  Future<CacheStoreStats> stats() async {
    final total = _entries.values.fold<int>(
      0,
      (sum, entry) => sum + entry.meta.sizeBytes,
    );
    return CacheStoreStats(entryCount: _entries.length, totalSizeBytes: total);
  }

  @override
  Future<void> touch(String key) async {
    final entry = _entries[key];
    if (entry == null) return;
    _entries[key] = CachedImageData(
      entry.bytes,
      entry.meta.copyWith(touchedAt: DateTime.now()),
    );
  }

  @override
  Future<void> write(
    String key,
    Uint8List bytes, {
    DateTime? expiresAt,
    String? etag,
  }) async {
    final now = DateTime.now();
    _entries[key] = CachedImageData(
      bytes,
      CacheEntryMeta(
        key: key,
        sizeBytes: bytes.length,
        createdAt: now,
        touchedAt: now,
        expiresAt: expiresAt,
        etag: etag,
      ),
    );
  }
}

final Uint8List _onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAA'
  'AAYAAjCB0C8AAAAASUVORK5CYII=',
);
