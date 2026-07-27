import 'dart:typed_data';

import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_image_cache/src/data/data.dart';
import 'package:flutter_test/flutter_test.dart';

const _sourceA = NetworkImageSource('https://api.example.com/avatar/1.jpg');
const _sourceB = NetworkImageSource('https://api.example.com/avatar/87.jpg');

void main() {
  group('default cache-key collision regressions', () {
    test('known distinct avatar URLs generate distinct keys', () {
      final generator = AllValidationsKeyGenerator();

      expect(generator.generate(_sourceA), isNot(generator.generate(_sourceB)));
    });

    test('10,000 deterministic avatar URLs generate 10,000 unique keys', () {
      final generator = AllValidationsKeyGenerator();
      final keys = <String>{
        for (var index = 0; index < 10000; index++)
          generator.generate(
            NetworkImageSource('https://api.example.com/avatar/$index.jpg'),
          ),
      };

      expect(keys, hasLength(10000));
    });

    test(
      'manager never returns avatar A bytes for colliding avatar B',
      () async {
        final fetcher = _AvatarFetcher();
        final manager = ImageCacheManager(
          l1: LruMemoryStore(),
          l2: LruMemoryStore(),
          fetchers: [fetcher],
          keyGenerator: AllValidationsKeyGenerator(),
        );

        final resultA = await manager.getBytes(_sourceA);
        final resultB = await manager.getBytes(_sourceB);

        expect(resultA, _AvatarFetcher.bytesA);
        expect(resultB, _AvatarFetcher.bytesB);
        expect(fetcher.callCount, 2);
      },
    );

    test(
      'legacy colliding cache entries are not reused after migration',
      () async {
        const legacyCollisionKey = 'fbfcfdfe-ff00-5102-8304-05060708090a';
        final l1 = LruMemoryStore();
        final l2 = LruMemoryStore();
        await l1.write(legacyCollisionKey, _AvatarFetcher.bytesA);
        await l2.write(legacyCollisionKey, _AvatarFetcher.bytesA);
        final fetcher = _AvatarFetcher();
        final manager = ImageCacheManager(
          l1: l1,
          l2: l2,
          fetchers: [fetcher],
          keyGenerator: AllValidationsKeyGenerator(),
        );

        final resultB = await manager.getBytes(_sourceB);

        expect(resultB, _AvatarFetcher.bytesB);
        expect(fetcher.callCount, 1);
        expect(
          AllValidationsKeyGenerator().generate(_sourceB),
          isNot(legacyCollisionKey),
        );
      },
    );
  });
}

class _AvatarFetcher implements ImageFetcher {
  static final bytesA = Uint8List.fromList([1, 1, 1]);
  static final bytesB = Uint8List.fromList([8, 7, 8, 7]);

  int callCount = 0;

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    callCount++;
    final networkSource = source as NetworkImageSource;
    return switch (networkSource.url) {
      'https://api.example.com/avatar/1.jpg' => bytesA,
      'https://api.example.com/avatar/87.jpg' => bytesB,
      _ => throw StateError('Unexpected URL: ${networkSource.url}'),
    };
  }
}
