import 'dart:typed_data';

import 'package:all_image_cache/all_image_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('web-safe FNV implementation preserves legacy cache keys', () {
    final key = ValidationKeyGenerator().generate(
      BytesImageSource(Uint8List(0), uniqueKey: 'hello'),
    );

    expect(key, '0c3a87dcb8c4e5d2');
  });
}
