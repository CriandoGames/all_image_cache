import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_image_cache/src/data/data.dart';
import 'package:flutter_test/flutter_test.dart';

class _HeaderAwareFetcher implements ImageFetcher {
  int callCount = 0;

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    callCount++;
    final network = source as NetworkImageSource;
    final token = network.headers?['Authorization'] ?? 'public';
    final bytes = Uint8List.fromList(utf8.encode('${network.url}|$token'));
    onProgress?.call(bytes.length, bytes.length);
    return bytes;
  }
}

class _FailingCompressor implements ImageCompressor {
  const _FailingCompressor();

  @override
  Future<Uint8List> compress(Uint8List bytes, ImageCompressOptions options) {
    throw StateError('compress failed');
  }
}

class _CountingCompressor implements ImageCompressor {
  int callCount = 0;

  @override
  Future<Uint8List> compress(
    Uint8List bytes,
    ImageCompressOptions options,
  ) async {
    callCount++;
    return Uint8List.fromList([...bytes, 0]);
  }
}

class _ThrowingEntriesStore extends LruMemoryStore {
  @override
  Future<List<CacheEntryMeta>> entries() {
    throw StateError('entries failed');
  }
}

ImageCacheManager _manager({
  required ImageCacheStore l1,
  required ImageCacheStore l2,
  required ImageFetcher fetcher,
  CacheKeyGenerator? keyGenerator,
  ImageCompressor compressor = const NoopImageCompressor(),
  CleanupStrategy cleanupStrategy = const NoCleanupStrategy(),
  int? maxEntries,
  int? maxSizeBytes,
  Duration? negativeCacheDuration,
}) {
  return ImageCacheManager(
    l1: l1,
    l2: l2,
    fetchers: [fetcher],
    keyGenerator: keyGenerator ?? ValidationKeyGenerator(),
    compressor: compressor,
    cleanupStrategy: cleanupStrategy,
    maxEntries: maxEntries,
    maxSizeBytes: maxSizeBytes,
    negativeCacheDuration: negativeCacheDuration,
  );
}

void main() {
  group('network headers', () {
    test('NetworkImageSource equality and hashCode include headers', () {
      final a = NetworkImageSource(
        'https://api.example.com/avatar',
        headers: {'Authorization': 'Bearer a'},
      );
      final sameDifferentOrder = NetworkImageSource(
        'https://api.example.com/avatar',
        headers: {'X-Tenant': '1', 'Authorization': 'Bearer a'},
      );
      final sameOrderChanged = NetworkImageSource(
        'https://api.example.com/avatar',
        headers: {'Authorization': 'Bearer a', 'X-Tenant': '1'},
      );
      final b = NetworkImageSource(
        'https://api.example.com/avatar',
        headers: {'Authorization': 'Bearer b'},
      );

      expect(a, isNot(equals(b)));
      expect(sameDifferentOrder, equals(sameOrderChanged));
      expect(sameDifferentOrder.hashCode, sameOrderChanged.hashCode);
    });

    test(
      'ValidationKeyGenerator includes headers with deterministic order',
      () {
        final gen = ValidationKeyGenerator();
        final noHeaders = NetworkImageSource('https://api.example.com/avatar');
        final tokenA = NetworkImageSource(
          'https://api.example.com/avatar',
          headers: {'Authorization': 'Bearer a', 'X-Tenant': '1'},
        );
        final tokenAReordered = NetworkImageSource(
          'https://api.example.com/avatar',
          headers: {'X-Tenant': '1', 'Authorization': 'Bearer a'},
        );
        final tokenB = NetworkImageSource(
          'https://api.example.com/avatar',
          headers: {'Authorization': 'Bearer b', 'X-Tenant': '1'},
        );

        expect(gen.generate(tokenA), gen.generate(tokenAReordered));
        expect(gen.generate(tokenA), isNot(gen.generate(noHeaders)));
        expect(gen.generate(tokenA), isNot(gen.generate(tokenB)));
      },
    );

    test(
      'AllValidationsKeyGenerator includes headers with deterministic order',
      () {
        final gen = AllValidationsKeyGenerator();
        final tokenA = NetworkImageSource(
          'https://api.example.com/avatar',
          headers: {'Authorization': 'Bearer a', 'X-Tenant': '1'},
        );
        final tokenAReordered = NetworkImageSource(
          'https://api.example.com/avatar',
          headers: {'X-Tenant': '1', 'Authorization': 'Bearer a'},
        );
        final tokenB = NetworkImageSource(
          'https://api.example.com/avatar',
          headers: {'Authorization': 'Bearer b', 'X-Tenant': '1'},
        );

        expect(gen.generate(tokenA), gen.generate(tokenAReordered));
        expect(gen.generate(tokenA), isNot(gen.generate(tokenB)));
      },
    );

    test(
      'manager does not reuse cached bytes across different headers',
      () async {
        final fetcher = _HeaderAwareFetcher();
        final manager = _manager(
          l1: LruMemoryStore(),
          l2: LruMemoryStore(),
          fetcher: fetcher,
        );
        final tokenA = NetworkImageSource(
          'https://api.example.com/avatar',
          headers: {'Authorization': 'Bearer a'},
        );
        final tokenB = NetworkImageSource(
          'https://api.example.com/avatar',
          headers: {'Authorization': 'Bearer b'},
        );

        final a = await manager.getBytes(tokenA);
        final b = await manager.getBytes(tokenB);

        expect(utf8.decode(a), contains('Bearer a'));
        expect(utf8.decode(b), contains('Bearer b'));
        expect(fetcher.callCount, 2);
      },
    );
  });

  group('expiration and failure behavior', () {
    test(
      'expired L1 entry is ignored and fresh L2 entry repopulates memory',
      () async {
        final fetcher = _HeaderAwareFetcher();
        final l1 = LruMemoryStore();
        final l2 = LruMemoryStore();
        final manager = _manager(l1: l1, l2: l2, fetcher: fetcher);
        final source = NetworkImageSource('https://api.example.com/avatar');
        final key = ValidationKeyGenerator().generate(source);
        final expired = DateTime.now().subtract(const Duration(seconds: 1));
        final fresh = DateTime.now().add(const Duration(days: 1));

        await l1.write(
          key,
          Uint8List.fromList(utf8.encode('stale')),
          expiresAt: expired,
        );
        await l2.write(
          key,
          Uint8List.fromList(utf8.encode('fresh')),
          expiresAt: fresh,
        );

        final result = await manager.getBytes(source);

        expect(utf8.decode(result), 'fresh');
        expect(fetcher.callCount, 0);
        expect(utf8.decode((await l1.read(key))!.bytes), 'fresh');
      },
    );

    test('expired L1 and L2 entries force a new fetch', () async {
      final fetcher = _HeaderAwareFetcher();
      final l1 = LruMemoryStore();
      final l2 = LruMemoryStore();
      final manager = _manager(l1: l1, l2: l2, fetcher: fetcher);
      final source = NetworkImageSource('https://api.example.com/avatar');
      final key = ValidationKeyGenerator().generate(source);
      final expired = DateTime.now().subtract(const Duration(seconds: 1));

      await l1.write(
        key,
        Uint8List.fromList(utf8.encode('stale-l1')),
        expiresAt: expired,
      );
      await l2.write(
        key,
        Uint8List.fromList(utf8.encode('stale-l2')),
        expiresAt: expired,
      );

      final result = await manager.getBytes(source);

      expect(utf8.decode(result), 'https://api.example.com/avatar|public');
      expect(fetcher.callCount, 1);
    });

    test(
      'expired disk entry is returned as stale when refresh fails',
      () async {
        final l1 = LruMemoryStore();
        final l2 = LruMemoryStore();
        final manager = _manager(
          l1: l1,
          l2: l2,
          fetcher: const _ThrowingFetcher(
            ImageNetworkException(cause: SocketException('offline')),
          ),
        );
        final source = NetworkImageSource('https://api.example.com/avatar');
        final key = ValidationKeyGenerator().generate(source);
        final expired = DateTime.now().subtract(const Duration(seconds: 1));

        await l2.write(
          key,
          Uint8List.fromList(utf8.encode('stale-but-useful')),
          expiresAt: expired,
        );

        final result = await manager.getBytes(source);

        expect(utf8.decode(result), 'stale-but-useful');
      },
    );

    test('negative cache avoids repeated configured HTTP errors', () async {
      final fetcher = _CountingThrowingFetcher(
        const ImageHttpException('not found', statusCode: 404),
      );
      final manager = _manager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetcher: fetcher,
        negativeCacheDuration: const Duration(minutes: 1),
      );
      final source = NetworkImageSource('https://api.example.com/missing.png');

      await expectLater(
        manager.getBytes(source),
        throwsA(isA<ImageHttpException>()),
      );
      await expectLater(
        manager.getBytes(source),
        throwsA(isA<ImageHttpException>()),
      );

      expect(fetcher.callCount, 1);
    });

    test('negative cache ignores unconfigured HTTP status codes', () async {
      final fetcher = _CountingThrowingFetcher(
        const ImageHttpException('forbidden', statusCode: 403),
      );
      final manager = _manager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetcher: fetcher,
        negativeCacheDuration: const Duration(minutes: 1),
      );
      final source = NetworkImageSource('https://api.example.com/private.png');

      await expectLater(
        manager.getBytes(source),
        throwsA(isA<ImageHttpException>()),
      );
      await expectLater(
        manager.getBytes(source),
        throwsA(isA<ImageHttpException>()),
      );

      expect(fetcher.callCount, 2);
    });

    test(
      'compressor failure propagates and does not write partial cache',
      () async {
        final fetcher = _HeaderAwareFetcher();
        final l1 = LruMemoryStore();
        final l2 = LruMemoryStore();
        final manager = _manager(
          l1: l1,
          l2: l2,
          fetcher: fetcher,
          compressor: const _FailingCompressor(),
        );
        final source = NetworkImageSource('https://api.example.com/avatar');
        final key = ValidationKeyGenerator().generate(source);

        await expectLater(manager.getBytes(source), throwsStateError);

        expect(await l1.read(key), isNull);
        expect(await l2.read(key), isNull);
        expect(fetcher.callCount, 1);
      },
    );

    test('cleanup failure is swallowed after successful store', () async {
      final fetcher = _HeaderAwareFetcher();
      final l2 = _ThrowingEntriesStore();
      final manager = _manager(
        l1: LruMemoryStore(),
        l2: l2,
        fetcher: fetcher,
        cleanupStrategy: const LruCleanupStrategy(),
        maxEntries: 1,
      );
      final source = NetworkImageSource('https://api.example.com/avatar');
      final key = ValidationKeyGenerator().generate(source);

      final result = await manager.getBytes(source);

      expect(result, isNotEmpty);
      expect(await l2.read(key), isNotNull);
    });
  });

  group('svg behavior', () {
    final svgBytes = Uint8List.fromList(
      utf8.encode(
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10">'
        '<circle cx="5" cy="5" r="5"/>'
        '</svg>',
      ),
    );

    test('getBytes stores SVG without passing it through compressor', () async {
      final fetcher = _StaticBytesFetcher(svgBytes);
      final compressor = _CountingCompressor();
      final manager = _manager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetcher: fetcher,
        compressor: compressor,
      );

      final result = await manager.getBytes(
        NetworkImageSource('https://api.example.com/icon.svg'),
      );

      expect(result, svgBytes);
      expect(compressor.callCount, 0);
    });

    test('putBytes stores SVG without passing it through compressor', () async {
      final compressor = _CountingCompressor();
      final l2 = LruMemoryStore();
      final manager = _manager(
        l1: LruMemoryStore(),
        l2: l2,
        fetcher: _HeaderAwareFetcher(),
        compressor: compressor,
      );

      await manager.putBytes('svg-key', svgBytes);

      expect((await l2.read('svg-key'))!.bytes, svgBytes);
      expect(compressor.callCount, 0);
    });

    test('raster bytes still pass through compressor', () async {
      final compressor = _CountingCompressor();
      final manager = _manager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetcher: _StaticBytesFetcher(Uint8List.fromList([1, 2, 3])),
        compressor: compressor,
      );

      final result = await manager.getBytes(
        NetworkImageSource('https://api.example.com/image.png'),
      );

      expect(result, [1, 2, 3, 0]);
      expect(compressor.callCount, 1);
    });
  });
}

class _StaticBytesFetcher implements ImageFetcher {
  _StaticBytesFetcher(this.bytes);

  final Uint8List bytes;

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    onProgress?.call(bytes.length, bytes.length);
    return bytes;
  }
}

class _ThrowingFetcher implements ImageFetcher {
  const _ThrowingFetcher(this.error);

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

class _CountingThrowingFetcher implements ImageFetcher {
  _CountingThrowingFetcher(this.error);

  final Object error;
  int callCount = 0;

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    callCount++;
    throw error;
  }
}
