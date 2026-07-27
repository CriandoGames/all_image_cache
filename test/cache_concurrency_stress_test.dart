import 'dart:async';
import 'dart:typed_data';

import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_image_cache/src/data/data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final generator = ValidationKeyGenerator();

  test(
    'A-Z invalidation and refresh remain deterministic out of order',
    () async {
      final l1 = LruMemoryStore();
      final l2 = LruMemoryStore();
      final fetcher = _PerSourceControlledFetcher();
      final manager = _manager(l1, l2, fetcher);
      final sources = _sources();

      final originalRequests = <String, Future<Uint8List>>{
        for (final entry in sources.entries)
          entry.key: manager.getBytes(entry.value),
      };
      await Future.wait(
        sources.keys.map((letter) => fetcher.started(letter, 0)),
      );

      for (final letter in const ['A', 'B', 'C', 'D', 'E']) {
        await manager.evictSource(sources[letter]!);
      }

      final refreshRequests = <String, Future<Uint8List>>{};
      for (final letter in const ['F', 'G', 'H', 'I', 'J']) {
        refreshRequests[letter] = manager.refresh(sources[letter]!);
      }
      await Future.wait(
        refreshRequests.keys.map((letter) => fetcher.started(letter, 1)),
      );

      for (final letter in refreshRequests.keys.toList().reversed) {
        fetcher.complete(letter, 1, _bytes(letter, version: 2));
      }
      for (final entry in refreshRequests.entries) {
        expect(await entry.value, _bytes(entry.key, version: 2));
      }

      for (final letter in sources.keys.toList().reversed) {
        fetcher.complete(letter, 0, _bytes(letter, version: 1));
      }
      for (final entry in originalRequests.entries) {
        expect(await entry.value, _bytes(entry.key, version: 1));
      }

      for (final entry in sources.entries) {
        final letter = entry.key;
        final key = generator.generate(entry.value);
        final memory = await l1.read(key);
        final disk = await l2.read(key);
        if ('ABCDE'.contains(letter)) {
          expect(memory, isNull, reason: '$letter must stay evicted from L1');
          expect(disk, isNull, reason: '$letter must stay evicted from L2');
        } else {
          final expectedVersion = 'FGHIJ'.contains(letter) ? 2 : 1;
          expect(
            memory!.bytes,
            _bytes(letter, version: expectedVersion),
            reason: '$letter L1 received another source/version',
          );
          expect(
            disk!.bytes,
            _bytes(letter, version: expectedVersion),
            reason: '$letter L2 received another source/version',
          );
        }
      }
    },
  );

  test('clear keeps A-Z empty after all older requests finish', () async {
    final l1 = LruMemoryStore();
    final l2 = LruMemoryStore();
    final fetcher = _PerSourceControlledFetcher();
    final manager = _manager(l1, l2, fetcher);
    final sources = _sources();

    final requests = <String, Future<Uint8List>>{
      for (final entry in sources.entries)
        entry.key: manager.getBytes(entry.value),
    };
    await Future.wait(sources.keys.map((letter) => fetcher.started(letter, 0)));

    await manager.clear();

    for (final letter in sources.keys.toList().reversed) {
      fetcher.complete(letter, 0, _bytes(letter, version: 1));
    }
    for (final entry in requests.entries) {
      expect(await entry.value, _bytes(entry.key, version: 1));
    }

    expect((await l1.stats()).entryCount, 0);
    expect((await l2.stats()).entryCount, 0);
  });
}

Map<String, NetworkImageSource> _sources() {
  return <String, NetworkImageSource>{
    for (var code = 65; code <= 90; code++)
      String.fromCharCode(code): NetworkImageSource(
        'https://example.test/${String.fromCharCode(code)}.png',
      ),
  };
}

Uint8List _bytes(String letter, {required int version}) {
  return Uint8List.fromList([letter.codeUnitAt(0), version]);
}

ImageCacheManager _manager(
  ImageCacheStore l1,
  ImageCacheStore l2,
  ImageFetcher fetcher,
) {
  return ImageCacheManager(
    l1: l1,
    l2: l2,
    fetchers: [fetcher],
    keyGenerator: ValidationKeyGenerator(),
  );
}

class _PerSourceControlledFetcher implements ImageFetcher {
  final _requests = <String, List<_ControlledRequest>>{};

  Future<void> started(String letter, int index) async {
    while ((_requests[letter]?.length ?? 0) <= index) {
      await Future<void>.delayed(Duration.zero);
    }
    await _requests[letter]![index].started.future;
  }

  void complete(String letter, int index, Uint8List bytes) {
    _requests[letter]![index].result.complete(bytes);
  }

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) {
    final networkSource = source as NetworkImageSource;
    final letter = Uri.parse(networkSource.url).pathSegments.single[0];
    final request = _ControlledRequest();
    _requests.putIfAbsent(letter, () => <_ControlledRequest>[]).add(request);
    request.started.complete();
    return request.result.future;
  }
}

class _ControlledRequest {
  final started = Completer<void>();
  final result = Completer<Uint8List>();
}
