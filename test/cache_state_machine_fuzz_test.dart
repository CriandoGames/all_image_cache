import 'dart:math';
import 'dart:typed_data';

import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_image_cache/src/data/data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'deterministic state-machine fuzz preserves cache invariants',
    () async {
      const baseSeed = 12345;
      const sequenceCount = 100;
      const operationsPerSequence = 50;

      for (var sequence = 0; sequence < sequenceCount; sequence++) {
        final random = Random(baseSeed + sequence);
        final l1 = LruMemoryStore();
        final l2 = LruMemoryStore();
        final fetcher = _StateMachineFetcher();
        final generator = ValidationKeyGenerator();
        final manager = ImageCacheManager(
          l1: l1,
          l2: l2,
          fetchers: [fetcher],
          keyGenerator: generator,
          negativeCacheDuration: const Duration(minutes: 1),
        );
        final sources = <NetworkImageSource>[
          for (var id = 0; id < 5; id++)
            NetworkImageSource(
              'https://example.test/avatar',
              headers: {'Authorization': 'Bearer $id'},
            ),
        ];
        final model = <int, _ModelEntry>{};

        for (var step = 0; step < operationsPerSequence; step++) {
          final id = random.nextInt(sources.length);
          final source = sources[id];
          final operation = random.nextInt(8);
          final reason =
              'seed=${baseSeed + sequence}, step=$step, '
              'operation=$operation, source=$id';

          switch (operation) {
            case 0:
              final result = await manager.getBytes(source);
              final current = model[id];
              if (current == null || current.expired) {
                model[id] = _ModelEntry(Uint8List.fromList(result));
              } else {
                expect(result, current.bytes, reason: reason);
              }
              _expectOwnedBy(result, id, reason);
            case 1:
              final bytes = Uint8List.fromList([id, 128 + random.nextInt(128)]);
              await manager.putSourceBytes(source, bytes);
              model[id] = _ModelEntry(bytes);
            case 2:
              final result = await manager.refresh(source);
              _expectOwnedBy(result, id, reason);
              model[id] = _ModelEntry(Uint8List.fromList(result));
            case 3:
              await manager.evictSource(source);
              model.remove(id);
            case 4:
              await manager.clear();
              model.clear();
            case 5:
              final current = model[id];
              if (current != null) {
                await _expire(
                  l1,
                  l2,
                  generator.generate(source),
                  current.bytes,
                );
                current.expired = true;
                fetcher.nextError = const ImageHttpException(
                  'transient',
                  statusCode: 503,
                );
                final stale = await manager.getBytes(source);
                expect(stale, current.bytes, reason: reason);
              }
            case 6:
              final current = model[id];
              if (current != null) {
                await _expire(
                  l1,
                  l2,
                  generator.generate(source),
                  current.bytes,
                );
                current.expired = true;
                fetcher.nextError = const ImageHttpException(
                  'unauthorized',
                  statusCode: 401,
                );
                await expectLater(
                  manager.getBytes(source),
                  throwsA(isA<ImageHttpException>()),
                  reason: reason,
                );
              }
            case 7:
              await manager.evictSource(source);
              model.remove(id);
              fetcher.nextError = const ImageHttpException(
                'missing',
                statusCode: 404,
              );
              await expectLater(
                manager.getBytes(source),
                throwsA(isA<ImageHttpException>()),
                reason: reason,
              );
              final bytes = Uint8List.fromList([id, 64 + random.nextInt(64)]);
              await manager.putSourceBytes(source, bytes);
              model[id] = _ModelEntry(bytes);
              expect(await manager.getBytes(source), bytes, reason: reason);
          }

          await _verifyStores(
            l1: l1,
            l2: l2,
            sources: sources,
            generator: generator,
            model: model,
            reason: reason,
          );
        }

        await manager.dispose();
      }
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

Future<void> _verifyStores({
  required ImageCacheStore l1,
  required ImageCacheStore l2,
  required List<NetworkImageSource> sources,
  required CacheKeyGenerator generator,
  required Map<int, _ModelEntry> model,
  required String reason,
}) async {
  for (var id = 0; id < sources.length; id++) {
    final key = generator.generate(sources[id]);
    final memory = await l1.read(key);
    final disk = await l2.read(key);
    final expected = model[id];
    if (expected == null) {
      expect(memory, isNull, reason: '$reason; unexpected L1 for $id');
      expect(disk, isNull, reason: '$reason; unexpected L2 for $id');
      continue;
    }

    expect(memory, isNotNull, reason: '$reason; missing L1 for $id');
    expect(disk, isNotNull, reason: '$reason; missing L2 for $id');
    expect(memory!.bytes, expected.bytes, reason: '$reason; L1 mismatch $id');
    expect(disk!.bytes, expected.bytes, reason: '$reason; L2 mismatch $id');
    expect(
      memory.meta.isExpired,
      expected.expired,
      reason: '$reason; L1 expiration mismatch $id',
    );
    expect(
      disk.meta.isExpired,
      expected.expired,
      reason: '$reason; L2 expiration mismatch $id',
    );
    _expectOwnedBy(memory.bytes, id, reason);
    _expectOwnedBy(disk.bytes, id, reason);
  }
}

Future<void> _expire(
  ImageCacheStore l1,
  ImageCacheStore l2,
  String key,
  Uint8List bytes,
) async {
  final expiresAt = DateTime.now().subtract(const Duration(seconds: 1));
  await l1.write(key, bytes, expiresAt: expiresAt);
  await l2.write(key, bytes, expiresAt: expiresAt);
}

void _expectOwnedBy(Uint8List bytes, int id, String reason) {
  expect(bytes, isNotEmpty, reason: reason);
  expect(bytes.first, id, reason: '$reason; cross-source contamination');
}

class _ModelEntry {
  _ModelEntry(Uint8List bytes)
    : bytes = Uint8List.fromList(bytes),
      expired = false;

  final Uint8List bytes;
  bool expired;
}

class _StateMachineFetcher implements ImageFetcher {
  final _versions = <int, int>{};
  Object? nextError;

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    final error = nextError;
    nextError = null;
    if (error != null) throw error;

    final network = source as NetworkImageSource;
    final authorization = network.headers!['Authorization']!;
    final id = int.parse(authorization.substring('Bearer '.length));
    final version = (_versions[id] ?? 0) + 1;
    _versions[id] = version;
    final bytes = Uint8List.fromList([id, version & 0xff]);
    onProgress?.call(bytes.length, bytes.length);
    return bytes;
  }
}
