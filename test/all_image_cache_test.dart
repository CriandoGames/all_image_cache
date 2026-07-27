import 'dart:typed_data';

import 'package:all_image_cache/all_image_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('domain contracts (smoke)', () {
    test('NoopImageCompressor retorna os bytes sem alterar', () async {
      final bytes = Uint8List.fromList([1, 2, 3]);
      final result = await const NoopImageCompressor().compress(
        bytes,
        const ImageCompressOptions(),
      );
      expect(result, same(bytes));
    });

    test('NoopCacheLogger não lança ao logar', () {
      const logger = NoopCacheLogger();
      expect(
        () => logger.log(const CacheEvent(CacheEventType.miss, key: 'k')),
        returnsNormally,
      );
    });

    test('ImageSource: NetworkImageSource com mesma url é igual', () {
      final a = NetworkImageSource('https://x.com/a.png');
      final b = NetworkImageSource('https://x.com/a.png');
      expect(a, equals(b));
    });

    test('CacheEntryMeta.isExpired respeita expiresAt', () {
      final past = CacheEntryMeta(
        key: 'k',
        sizeBytes: 10,
        createdAt: DateTime.now().subtract(const Duration(days: 2)),
        touchedAt: DateTime.now(),
        expiresAt: DateTime.now().subtract(const Duration(days: 1)),
      );
      expect(past.isExpired, isTrue);

      final future = past.copyWith(
        expiresAt: DateTime.now().add(const Duration(days: 1)),
      );
      expect(future.isExpired, isFalse);
    });
  });
}
