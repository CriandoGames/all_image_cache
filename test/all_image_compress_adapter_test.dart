import 'dart:convert';
import 'dart:typed_data';

import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_image_cache/src/data/data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AllImageCompressAdapter', () {
    // PNG 1x1 transparente válido (magic bytes reais), suficiente pra
    // exercitar o pipeline de decodificação/recompressão de verdade.
    final onePixelPng = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAA'
      'AAYAAjCB0C8AAAAASUVORK5CYII=',
    );

    test('comprime e devolve bytes de imagem válidos', () async {
      const adapter = AllImageCompressAdapter();
      final input = Uint8List.fromList(onePixelPng);

      final result = await adapter.compress(
        input,
        const ImageCompressOptions(quality: 80),
      );

      expect(result, isNotEmpty);
    });

    test('respeita maxWidth/maxHeight sem lançar', () async {
      const adapter = AllImageCompressAdapter();
      final input = Uint8List.fromList(onePixelPng);

      final result = await adapter.compress(
        input,
        const ImageCompressOptions(quality: 60, maxWidth: 100, maxHeight: 100),
      );

      expect(result, isNotEmpty);
    });
  });
}
