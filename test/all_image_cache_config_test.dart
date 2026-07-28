import 'dart:io';
import 'dart:typed_data';

import 'package:all_image_cache/all_image_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AllImageCache (config pública)', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp(
        'all_image_cache_config_test_',
      );
    });

    tearDown(() async {
      await AllImageCache.dispose();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('instance lança StateError antes de init', () {
      AllImageCache.debugReset();
      expect(() => AllImageCache.instance, throwsStateError);
    });

    test(
      'init monta a engine de produção e resolve fim a fim (BytesImageSource)',
      () async {
        final manager = await AllImageCache.init(
          cacheDirectoryPath: tempDir.path,
          containerName: 'test_container_${tempDir.path.hashCode}',
        );

        expect(AllImageCache.isInitialized, isTrue);
        expect(identical(AllImageCache.instance, manager), isTrue);

        final bytes = Uint8List.fromList([1, 2, 3, 4, 5]);
        final source = BytesImageSource(bytes, uniqueKey: 'meu-avatar');

        final first = await manager.getBytes(source);
        expect(first, equals(bytes));

        final second = await manager.getBytes(source); // hit de memória
        expect(second, equals(bytes));
      },
    );

    test('debugOverride permite injetar uma engine fake em testes', () async {
      final fakeManager = await AllImageCache.init(
        cacheDirectoryPath: tempDir.path,
        containerName: 'test_container_override_${tempDir.path.hashCode}',
      );

      AllImageCache.debugReset();
      AllImageCache.debugOverride(fakeManager);

      expect(identical(AllImageCache.instance, fakeManager), isTrue);
    });

    test('compressor customizado sobrepõe enableCompression', () async {
      var called = false;
      final manager = await AllImageCache.init(
        cacheDirectoryPath: tempDir.path,
        containerName: 'test_container_compressor_${tempDir.path.hashCode}',
        enableCompression:
            true, // deveria ser ignorado por causa do compressor abaixo
        compressor: _RecordingCompressor(() => called = true),
      );

      await manager.putBytes('k1', Uint8List.fromList([1, 2, 3]));

      expect(called, isTrue);
    });

    test('keyGenerator customizado é realmente usado pela engine', () async {
      final manager = await AllImageCache.init(
        cacheDirectoryPath: tempDir.path,
        containerName: 'test_container_keygen_${tempDir.path.hashCode}',
        keyGenerator: _FixedKeyGenerator('sempre-a-mesma-chave'),
      );

      final a = BytesImageSource(Uint8List.fromList([1, 2, 3]), uniqueKey: 'a');
      final b = BytesImageSource(Uint8List.fromList([9, 9, 9]), uniqueKey: 'b');

      final resultA = await manager.getBytes(a);
      final resultB = await manager.getBytes(b);

      // O keyGenerator customizado colapsa qualquer fonte na mesma chave,
      // então a segunda chamada bate no cache da primeira em vez de buscar
      // os bytes de "b" — prova que a engine realmente usa o generator
      // injetado, não um default interno.
      expect(resultB, equals(resultA));

      final stats = await manager.l2Stats();
      expect(stats.entryCount, 1);
    });
  });
}

class _RecordingCompressor implements ImageCompressor {
  _RecordingCompressor(this.onCalled);

  final void Function() onCalled;

  @override
  Future<Uint8List> compress(
    Uint8List bytes,
    ImageCompressOptions options,
  ) async {
    onCalled();
    return bytes;
  }
}

class _FixedKeyGenerator implements CacheKeyGenerator {
  _FixedKeyGenerator(this.key);

  final String key;

  @override
  String generate(ImageSource source) => key;
}
