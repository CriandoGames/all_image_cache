import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_image_cache/src/data/data.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fetcher determinístico: devolve os bytes UTF-8 da própria URL. Conta
/// quantas vezes foi chamado, pra validar dedupe/hit sem rede real.
class _FakeNetworkFetcher implements ImageFetcher {
  int callCount = 0;
  Object? throwError;

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    callCount++;
    if (throwError != null) throw throwError!;
    final url = (source as NetworkImageSource).url;
    return Uint8List.fromList(utf8.encode(url));
  }
}

/// Fetcher controlado por um [Completer] externo — usado pra testar dedupe
/// de chamadas concorrentes com timing exato.
class _ControlledFetcher implements ImageFetcher {
  _ControlledFetcher(this._result);

  final Future<Uint8List> _result;
  int callCount = 0;

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) {
    callCount++;
    return _result;
  }
}

/// Compressor fake: corta os bytes pela metade, só pra provar que a engine
/// realmente usa o resultado comprimido (e não os bytes originais).
class _HalvingCompressor implements ImageCompressor {
  ImageCompressOptions? lastOptions;

  @override
  Future<Uint8List> compress(
    Uint8List bytes,
    ImageCompressOptions options,
  ) async {
    lastOptions = options;
    return bytes.sublist(0, (bytes.length / 2).ceil());
  }
}

class _SpyLogger implements ImageCacheLogger {
  final List<CacheEvent> events = [];

  @override
  void log(CacheEvent event) => events.add(event);

  List<CacheEventType> get types => events.map((e) => e.type).toList();
}

void main() {
  group('ImageCacheManager — hits e miss', () {
    test('miss na primeira chamada, hit em memória na segunda', () async {
      final fetcher = _FakeNetworkFetcher();
      final manager = ImageCacheManager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetchers: [fetcher],
        keyGenerator: ValidationKeyGenerator(),
      );
      final source = NetworkImageSource('https://x.com/a.png');

      final first = await manager.getBytes(source);
      final second = await manager.getBytes(source);

      expect(first, equals(second));
      expect(fetcher.callCount, 1);
    });

    test('hit em disco repopula a memória sem rebuscar', () async {
      final fetcher = _FakeNetworkFetcher();
      final l1 = LruMemoryStore();
      final l2 = LruMemoryStore();
      final manager = ImageCacheManager(
        l1: l1,
        l2: l2,
        fetchers: [fetcher],
        keyGenerator: ValidationKeyGenerator(),
      );
      final source = NetworkImageSource('https://x.com/a.png');

      final bytes = await manager.getBytes(source);
      await l1.clear(); // simula L1 despejado, mas L2 continua com o dado

      final second = await manager.getBytes(source);

      expect(second, equals(bytes));
      expect(fetcher.callCount, 1); // não buscou de novo, veio do L2

      final key = ValidationKeyGenerator().generate(source);
      expect(await l1.read(key), isNotNull); // L1 foi repopulado
    });

    test(
      'chamadas concorrentes pra mesma fonte disparam um único fetch',
      () async {
        final completer = Completer<Uint8List>();
        final fetcher = _ControlledFetcher(completer.future);
        final manager = ImageCacheManager(
          l1: LruMemoryStore(),
          l2: LruMemoryStore(),
          fetchers: [fetcher],
          keyGenerator: ValidationKeyGenerator(),
        );
        final source = NetworkImageSource('https://x.com/a.png');

        final f1 = manager.getBytes(source);
        final f2 = manager.getBytes(source);

        // Deixa os hops de microtask (L1/L2, ambos síncronos por baixo)
        // rodarem até o ponto em que o fetch de verdade é disparado e trava
        // no completer — só então dá pra afirmar que só houve 1 chamada.
        await Future<void>.delayed(Duration.zero);
        expect(fetcher.callCount, 1);

        completer.complete(Uint8List.fromList([1, 2, 3]));
        final r1 = await f1;
        final r2 = await f2;
        expect(r1, equals(r2));
      },
    );

    test('fetcher que lança erro propaga e loga fetchError', () async {
      final fetcher = _FakeNetworkFetcher()..throwError = Exception('boom');
      final logger = _SpyLogger();
      final manager = ImageCacheManager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetchers: [fetcher],
        keyGenerator: ValidationKeyGenerator(),
        logger: logger,
      );
      final source = NetworkImageSource('https://x.com/a.png');

      await expectLater(manager.getBytes(source), throwsException);
      expect(logger.types, contains(CacheEventType.fetchError));
    });

    test('nenhum fetcher registrado lança StateError', () async {
      final manager = ImageCacheManager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetchers: const [],
        keyGenerator: ValidationKeyGenerator(),
      );
      final source = NetworkImageSource('https://x.com/a.png');

      await expectLater(manager.getBytes(source), throwsStateError);
    });
  });

  group('ImageCacheManager — compressão', () {
    test('grava os bytes comprimidos no L2, não os originais', () async {
      final fetcher = _FakeNetworkFetcher();
      final l2 = LruMemoryStore();
      final compressor = _HalvingCompressor();
      final manager = ImageCacheManager(
        l1: LruMemoryStore(),
        l2: l2,
        fetchers: [fetcher],
        keyGenerator: ValidationKeyGenerator(),
        compressor: compressor,
        compressOptions: const ImageCompressOptions(
          quality: 72,
          maxWidth: 1080,
          maxHeight: 720,
        ),
      );
      final source = NetworkImageSource('https://x.com/a.png');
      final key = ValidationKeyGenerator().generate(source);

      final result = await manager.getBytes(source);
      final rawLength = utf8.encode(source.url).length;
      final cached = await l2.read(key);

      expect(result.length, (rawLength / 2).ceil());
      expect(cached, isNotNull);
      expect(cached!.bytes.length, result.length);
      expect(cached.bytes, result);
      expect(compressor.lastOptions!.quality, 72);
      expect(compressor.lastOptions!.maxWidth, 1080);
      expect(compressor.lastOptions!.maxHeight, 720);
    });
  });

  group('ImageCacheManager — logging', () {
    test('sequência de eventos de um miss completo', () async {
      final fetcher = _FakeNetworkFetcher();
      final logger = _SpyLogger();
      final manager = ImageCacheManager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetchers: [fetcher],
        keyGenerator: ValidationKeyGenerator(),
        logger: logger,
      );
      final source = NetworkImageSource('https://x.com/a.png');

      await manager.getBytes(source);

      expect(logger.types, [
        CacheEventType.miss,
        CacheEventType.fetchStart,
        CacheEventType.fetchSuccess,
        CacheEventType.stored,
      ]);
    });

    test('segunda chamada loga só hitMemory', () async {
      final fetcher = _FakeNetworkFetcher();
      final logger = _SpyLogger();
      final manager = ImageCacheManager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetchers: [fetcher],
        keyGenerator: ValidationKeyGenerator(),
        logger: logger,
      );
      final source = NetworkImageSource('https://x.com/a.png');

      await manager.getBytes(source);
      logger.events.clear();
      await manager.getBytes(source);

      expect(logger.types, [CacheEventType.hitMemory]);
    });
  });

  group('ImageCacheManager — evict/clear/putBytes/cleanup', () {
    test('evict força rebuscar na próxima chamada', () async {
      final fetcher = _FakeNetworkFetcher();
      final manager = ImageCacheManager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetchers: [fetcher],
        keyGenerator: ValidationKeyGenerator(),
      );
      final source = NetworkImageSource('https://x.com/a.png');
      final key = ValidationKeyGenerator().generate(source);

      await manager.getBytes(source);
      await manager.evict(key);
      await manager.getBytes(source);

      expect(fetcher.callCount, 2);
    });

    test('putBytes disponibiliza a chave sem passar por fetch', () async {
      final fetcher = _FakeNetworkFetcher();
      final l1 = LruMemoryStore();
      final manager = ImageCacheManager(
        l1: l1,
        l2: LruMemoryStore(),
        fetchers: [fetcher],
        keyGenerator: ValidationKeyGenerator(),
      );

      await manager.putBytes('minha-chave', Uint8List.fromList([1, 2, 3]));

      final cached = await l1.read('minha-chave');
      expect(cached, isNotNull);
      expect(fetcher.callCount, 0);
    });

    test('l2Stats excludes entries that exist only in L1', () async {
      final l1 = LruMemoryStore();
      final l2 = LruMemoryStore();
      final manager = ImageCacheManager(
        l1: l1,
        l2: l2,
        fetchers: const [],
        keyGenerator: ValidationKeyGenerator(),
      );
      await l1.write('memory-only', Uint8List.fromList([1, 2, 3]));

      final l2Stats = await manager.l2Stats();
      expect(l2Stats.entryCount, 0);
      expect(l2Stats.totalSizeBytes, 0);

      // ignore: deprecated_member_use_from_same_package
      final compatibilityStats = await manager.stats();
      expect(compatibilityStats.entryCount, l2Stats.entryCount);
      expect(compatibilityStats.totalSizeBytes, l2Stats.totalSizeBytes);
    });

    test('precache carrega a fonte e deixa os bytes disponiveis', () async {
      final fetcher = _FakeNetworkFetcher();
      final l1 = LruMemoryStore();
      final l2 = LruMemoryStore();
      final manager = ImageCacheManager(
        l1: l1,
        l2: l2,
        fetchers: [fetcher],
        keyGenerator: ValidationKeyGenerator(),
      );
      final source = NetworkImageSource('https://x.com/precache.svg');
      final key = ValidationKeyGenerator().generate(source);

      await manager.precache(source);

      expect(await l1.read(key), isNotNull);
      expect(await l2.read(key), isNotNull);
      expect(fetcher.callCount, 1);
    });

    test('cleanup evita o excesso quando maxEntries é configurado', () async {
      final fetcher = _FakeNetworkFetcher();
      final l2 = LruMemoryStore();
      final manager = ImageCacheManager(
        l1: LruMemoryStore(),
        l2: l2,
        fetchers: [fetcher],
        keyGenerator: ValidationKeyGenerator(),
        cleanupStrategy: const LruCleanupStrategy(),
        maxEntries: 1,
      );

      await manager.getBytes(NetworkImageSource('https://x.com/a.png'));
      await manager.getBytes(NetworkImageSource('https://x.com/b.png'));

      final stats = await manager.l2Stats();
      expect(stats.entryCount, 1);
    });

    test(
      'sem cleanupStrategy configurada, nada é evictado por padrão',
      () async {
        final fetcher = _FakeNetworkFetcher();
        final l2 = LruMemoryStore();
        final manager = ImageCacheManager(
          l1: LruMemoryStore(),
          l2: l2,
          fetchers: [fetcher],
          keyGenerator: ValidationKeyGenerator(),
          maxEntries: 1, // sem estratégia -> NoCleanupStrategy -> não evita
        );

        await manager.getBytes(NetworkImageSource('https://x.com/a.png'));
        await manager.getBytes(NetworkImageSource('https://x.com/b.png'));

        final stats = await manager.l2Stats();
        expect(stats.entryCount, 2);
      },
    );

    test('clear remove tudo de L1 e L2', () async {
      final fetcher = _FakeNetworkFetcher();
      final l1 = LruMemoryStore();
      final l2 = LruMemoryStore();
      final manager = ImageCacheManager(
        l1: l1,
        l2: l2,
        fetchers: [fetcher],
        keyGenerator: ValidationKeyGenerator(),
      );

      await manager.getBytes(NetworkImageSource('https://x.com/a.png'));
      await manager.clear();

      expect((await l1.stats()).entryCount, 0);
      expect((await l2.stats()).entryCount, 0);
    });
  });

  group('ImageCacheManager - positive TTL', () {
    test('ttl por chamada grava expiresAt em L1 e L2', () async {
      final fetcher = _FakeNetworkFetcher();
      final l1 = LruMemoryStore();
      final l2 = LruMemoryStore();
      final manager = ImageCacheManager(
        l1: l1,
        l2: l2,
        fetchers: [fetcher],
        keyGenerator: ValidationKeyGenerator(),
      );
      final source = NetworkImageSource('https://x.com/avatar.png');
      final key = ValidationKeyGenerator().generate(source);

      await manager.getBytes(source, ttl: const Duration(days: 7));

      final memory = await l1.read(key);
      final disk = await l2.read(key);

      expect(memory!.meta.expiresAt, isNotNull);
      expect(disk!.meta.expiresAt, isNotNull);
      expect(disk.meta.expiresAt!.isAfter(DateTime.now()), isTrue);
    });

    test('ttl positivo adota entrada antiga sem expiresAt', () async {
      final fetcher = _FakeNetworkFetcher();
      final l1 = LruMemoryStore();
      final l2 = LruMemoryStore();
      final manager = ImageCacheManager(
        l1: l1,
        l2: l2,
        fetchers: [fetcher],
        keyGenerator: ValidationKeyGenerator(),
      );
      final source = NetworkImageSource('https://x.com/legacy.png');
      final key = ValidationKeyGenerator().generate(source);

      await manager.getBytes(source);
      expect((await l2.read(key))!.meta.expiresAt, isNull);

      await manager.getBytes(source, ttl: const Duration(days: 1));

      expect(fetcher.callCount, 1);
      expect((await l1.read(key))!.meta.expiresAt, isNotNull);
      expect((await l2.read(key))!.meta.expiresAt, isNotNull);
    });

    test('Duration.zero ignora entrada antiga sem expiresAt', () async {
      final fetcher = _FakeNetworkFetcher();
      final manager = ImageCacheManager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetchers: [fetcher],
        keyGenerator: ValidationKeyGenerator(),
      );
      final source = NetworkImageSource('https://x.com/legacy-zero.png');

      await manager.getBytes(source);
      await manager.getBytes(source, ttl: Duration.zero);

      expect(fetcher.callCount, 2);
    });

    test('defaultTtl expira entrada positiva e forca novo fetch', () async {
      final fetcher = _FakeNetworkFetcher();
      final manager = ImageCacheManager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetchers: [fetcher],
        keyGenerator: ValidationKeyGenerator(),
        defaultTtl: Duration.zero,
      );
      final source = NetworkImageSource('https://x.com/feed.png');

      await manager.getBytes(source);
      await Future<void>.delayed(Duration.zero);
      await manager.getBytes(source);

      expect(fetcher.callCount, 2);
    });

    test('ttlResolver fornece TTL quando a chamada nao informa um', () async {
      final fetcher = _FakeNetworkFetcher();
      final manager = ImageCacheManager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetchers: [fetcher],
        keyGenerator: ValidationKeyGenerator(),
        ttlResolver: (source) =>
            source is NetworkImageSource && source.url.contains('/avatar/')
                ? Duration.zero
                : null,
      );

      final avatar = NetworkImageSource('https://x.com/avatar/1.png');
      final banner = NetworkImageSource('https://x.com/banner/1.png');

      await manager.getBytes(avatar);
      await Future<void>.delayed(Duration.zero);
      await manager.getBytes(avatar);
      await manager.getBytes(banner);
      await manager.getBytes(banner);

      expect(fetcher.callCount, 3);
    });

    test('ttl por chamada tem prioridade sobre resolver e default', () async {
      final fetcher = _FakeNetworkFetcher();
      final manager = ImageCacheManager(
        l1: LruMemoryStore(),
        l2: LruMemoryStore(),
        fetchers: [fetcher],
        keyGenerator: ValidationKeyGenerator(),
        defaultTtl: Duration.zero,
        ttlResolver: (_) => Duration.zero,
      );
      final source = NetworkImageSource('https://x.com/override.png');

      await manager.getBytes(source, ttl: const Duration(days: 1));
      await Future<void>.delayed(Duration.zero);
      await manager.getBytes(source, ttl: const Duration(days: 1));

      expect(fetcher.callCount, 1);
    });
  });
}
