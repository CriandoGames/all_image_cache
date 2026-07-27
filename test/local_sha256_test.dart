import 'dart:convert';

import 'package:all_image_cache/src/data/hash/local_sha256.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('localSha256Hex FIPS PUB 180-4 vectors', () {
    test('empty message', () {
      expect(
        localSha256Hex(const []),
        'e3b0c44298fc1c149afbf4c8996fb924'
        '27ae41e4649b934ca495991b7852b855',
      );
    });

    test('abc', () {
      expect(
        localSha256Hex(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223'
        'b00361a396177a9cb410ff61f20015ad',
      );
    });

    test('multi-block message', () {
      expect(
        localSha256Hex(
          utf8.encode(
            'abcdbcdecdefdefgefghfghighijhijk'
            'ijkljklmklmnlmnomnopnopq',
          ),
        ),
        '248d6a61d20638b8e5c026930c3e6039'
        'a33ce45964ff2167f6ecedd419db06c1',
      );
    });
  });
}
