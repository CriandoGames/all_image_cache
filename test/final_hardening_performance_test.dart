import 'dart:collection';

import 'package:all_image_cache/all_image_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'cleanup skips scanning entries when count is within the only limit',
    () {
      final entries = _LengthOnlyEntries(5000);

      for (final strategy in const <CleanupStrategy>[
        TtlCleanupStrategy(),
        LruCleanupStrategy(),
      ]) {
        expect(
          strategy.selectForEviction(
            entries: entries,
            maxEntries: 5000,
            maxSizeBytes: null,
          ),
          isEmpty,
        );
      }
    },
  );
}

class _LengthOnlyEntries extends ListBase<CacheEntryMeta> {
  _LengthOnlyEntries(this._length);

  int _length;

  @override
  int get length => _length;

  @override
  set length(int value) => _length = value;

  @override
  CacheEntryMeta operator [](int index) {
    throw StateError('entries were scanned unnecessarily');
  }

  @override
  void operator []=(int index, CacheEntryMeta value) {
    throw UnsupportedError('read-only test list');
  }
}
