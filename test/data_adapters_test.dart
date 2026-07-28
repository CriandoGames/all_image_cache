import 'dart:async';
import 'dart:typed_data';

import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_image_cache/src/data/data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  group('LruMemoryStore', () {
    test('write + read devolve os mesmos bytes e meta', () async {
      final store = LruMemoryStore();
      final bytes = Uint8List.fromList([1, 2, 3]);

      await store.write('k1', bytes);
      final result = await store.read('k1');

      expect(result, isNotNull);
      expect(result!.bytes, equals(bytes));
      expect(result.meta.key, 'k1');
      expect(result.meta.sizeBytes, 3);
    });

    test('read de chave inexistente devolve null', () async {
      final store = LruMemoryStore();
      expect(await store.read('missing'), isNull);
    });

    test('evict por maxEntries remove o menos recentemente usado', () async {
      final store = LruMemoryStore(maxEntries: 2);
      await store.write('a', Uint8List.fromList([1]));
      await store.write('b', Uint8List.fromList([2]));
      // 'a' é tocado, então 'b' vira o menos recentemente usado.
      await store.read('a');
      await store.write('c', Uint8List.fromList([3]));

      expect(await store.read('b'), isNull);
      expect(await store.read('a'), isNotNull);
      expect(await store.read('c'), isNotNull);
    });

    test('maxSizeBytes evicts LRU entries until total fits', () async {
      final store = LruMemoryStore(maxEntries: 10, maxSizeBytes: 10);
      await store.write('a', Uint8List(6));
      await store.write('b', Uint8List(6));

      expect(await store.read('a'), isNull);
      expect(await store.read('b'), isNotNull);
      expect((await store.stats()).totalSizeBytes, lessThanOrEqualTo(10));
    });

    test('clear remove tudo', () async {
      final store = LruMemoryStore();
      await store.write('a', Uint8List.fromList([1]));
      await store.clear();
      final stats = await store.stats();
      expect(stats.entryCount, 0);
    });
  });

  group('ValidationKeyGenerator', () {
    test('mesma fonte gera sempre a mesma chave', () {
      final gen = ValidationKeyGenerator();
      final source = NetworkImageSource('https://x.com/a.png');
      expect(gen.generate(source), gen.generate(source));
    });

    test('fontes diferentes geram chaves diferentes', () {
      final gen = ValidationKeyGenerator();
      final a = NetworkImageSource('https://x.com/a.png');
      final b = NetworkImageSource('https://x.com/b.png');
      expect(gen.generate(a), isNot(equals(gen.generate(b))));
    });

    test('hash function customizada é usada', () {
      final gen = ValidationKeyGenerator(hash: (input) => 'fixed');
      final source = NetworkImageSource('https://x.com/a.png');
      expect(gen.generate(source), 'fixed');
    });
  });

  group('BytesPassthroughFetcher', () {
    test('devolve os bytes da BytesImageSource sem alterar', () async {
      const fetcher = BytesPassthroughFetcher();
      final bytes = Uint8List.fromList([9, 9, 9]);
      final source = BytesImageSource(bytes, uniqueKey: 'k');

      expect(fetcher.canFetch(source), isTrue);
      final result = await fetcher.fetch(source);
      expect(result, equals(bytes));
    });
  });

  group('NativeNetworkFetcher', () {
    test('falha cedo para URL vazia ou sem host', () async {
      final fetcher = NativeNetworkFetcher();

      await expectLater(
        fetcher.fetch(NetworkImageSource('')),
        throwsArgumentError,
      );
      await expectLater(
        fetcher.fetch(NetworkImageSource('notaurl')),
        throwsArgumentError,
      );
      await expectLater(
        fetcher.fetch(NetworkImageSource('file:///tmp/a.png')),
        throwsArgumentError,
      );

      fetcher.close();
    });

    test('rejects known Content-Length before reading the body', () async {
      var bodyWasListened = false;
      final body = Stream<List<int>>.multi((controller) {
        bodyWasListened = true;
        controller.close();
      });
      final fetcher = NativeNetworkFetcher(
        client: _StubClient(
          (_) async => http.StreamedResponse(body, 200, contentLength: 11),
        ),
        maxDownloadBytes: 10,
      );

      await expectLater(
        fetcher.fetch(NetworkImageSource('https://x.com/large.png')),
        throwsA(isA<ImageDownloadTooLargeException>()),
      );
      expect(bodyWasListened, isFalse);

      fetcher.close();
    });

    test(
      'rejects chunked body as soon as it exceeds maxDownloadBytes',
      () async {
        var emittedChunks = 0;
        Stream<List<int>> body() async* {
          for (final chunk in <List<int>>[
            List<int>.filled(6, 1),
            List<int>.filled(6, 2),
            List<int>.filled(6, 3),
          ]) {
            emittedChunks++;
            yield chunk;
          }
        }

        final fetcher = NativeNetworkFetcher(
          client: _StubClient((_) async => http.StreamedResponse(body(), 200)),
          maxDownloadBytes: 10,
        );

        await expectLater(
          fetcher.fetch(NetworkImageSource('https://x.com/chunked.png')),
          throwsA(isA<ImageDownloadTooLargeException>()),
        );
        expect(emittedChunks, 2);

        fetcher.close();
      },
    );

    test('produces a specific error when sending times out', () async {
      final never = Completer<http.StreamedResponse>();
      final fetcher = NativeNetworkFetcher(
        client: _StubClient((_) => never.future),
        timeout: const Duration(milliseconds: 20),
      );

      await expectLater(
        fetcher.fetch(NetworkImageSource('https://x.com/slow.png')),
        throwsA(isA<ImageNetworkTimeoutException>()),
      );

      fetcher.close();
    });

    test(
      'HTTP errors do not expose sensitive URL path or query data',
      () async {
        final fetcher = NativeNetworkFetcher(
          client: _StubClient(
            (_) async => http.StreamedResponse(const Stream.empty(), 403),
          ),
        );

        Object? captured;
        try {
          await fetcher.fetch(
            NetworkImageSource(
              'https://api.example.com/users/private/avatar.png?token=secret',
            ),
          );
        } catch (error) {
          captured = error;
        }

        expect(captured, isA<ImageHttpException>());
        expect(captured.toString(), isNot(contains('private')));
        expect(captured.toString(), isNot(contains('secret')));
        expect(
          (captured! as ImageHttpException).uri.toString(),
          'https://api.example.com',
        );

        fetcher.close();
      },
    );
  });

  group('TtlCleanupStrategy / LruCleanupStrategy', () {
    List<CacheEntryMeta> sampleEntries() {
      final now = DateTime.now();
      return [
        CacheEntryMeta(
          key: 'old',
          sizeBytes: 100,
          createdAt: now,
          touchedAt: now.subtract(const Duration(days: 5)),
          expiresAt: now.subtract(const Duration(hours: 1)),
        ),
        CacheEntryMeta(
          key: 'recent',
          sizeBytes: 100,
          createdAt: now,
          touchedAt: now,
          expiresAt: now.add(const Duration(days: 5)),
        ),
      ];
    }

    test('TTL evita entrada expirada quando maxEntries é excedido', () {
      const strategy = TtlCleanupStrategy();
      final evicted = strategy.selectForEviction(
        entries: sampleEntries(),
        maxEntries: 1,
        maxSizeBytes: null,
      );
      expect(evicted, ['old']);
    });

    test('LRU evita a entrada menos recentemente tocada', () {
      const strategy = LruCleanupStrategy();
      final evicted = strategy.selectForEviction(
        entries: sampleEntries(),
        maxEntries: 1,
        maxSizeBytes: null,
      );
      expect(evicted, ['old']);
    });

    test('nada a evictar quando dentro dos limites', () {
      const strategy = TtlCleanupStrategy();
      final evicted = strategy.selectForEviction(
        entries: sampleEntries(),
        maxEntries: 10,
        maxSizeBytes: null,
      );
      expect(evicted, isEmpty);
    });
  });
}

class _StubClient extends http.BaseClient {
  _StubClient(this.handler);

  final Future<http.StreamedResponse> Function(http.BaseRequest request)
      handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    return handler(request);
  }
}
