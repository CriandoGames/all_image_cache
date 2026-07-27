import 'dart:typed_data';

import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_image_cache/src/data/data.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('cleanup benchmark (observational, no threshold)', _runBenchmark);
}

Future<void> _runBenchmark() async {
  for (final entryCount in <int>[200, 1000, 5000]) {
    final l2 = LruMemoryStore(maxEntries: entryCount + 100);
    final l1 = LruMemoryStore(maxEntries: 10);
    final bytes = Uint8List(256);
    for (var index = 0; index < entryCount; index++) {
      await l2.write('seed-$index', bytes);
    }

    const samples = 30;
    final entriesWatch = Stopwatch()..start();
    for (var index = 0; index < samples; index++) {
      await l2.entries();
    }
    entriesWatch.stop();

    const strategy = TtlCleanupStrategy();
    await l2.write('over-limit', bytes);
    final overLimitEntries = await l2.entries();
    await l2.delete('over-limit');
    final cleanupWatch = Stopwatch()..start();
    for (var index = 0; index < samples; index++) {
      strategy.selectForEviction(
        entries: overLimitEntries,
        maxEntries: entryCount,
        maxSizeBytes: null,
      );
    }
    cleanupWatch.stop();

    final rawWriteWatch = Stopwatch()..start();
    for (var index = 0; index < samples; index++) {
      await l2.write('raw-$index', bytes);
      await l2.delete('raw-$index');
    }
    rawWriteWatch.stop();

    final manager = ImageCacheManager(
      l1: l1,
      l2: l2,
      fetchers: const [],
      keyGenerator: ValidationKeyGenerator(),
      cleanupStrategy: strategy,
      maxEntries: entryCount,
    );
    final managedWriteWatch = Stopwatch()..start();
    for (var index = 0; index < samples; index++) {
      await manager.putBytes('managed-$index', bytes);
    }
    managedWriteWatch.stop();

    // Benchmark output is intentionally human-readable and not library logging.
    // ignore: avoid_print
    print(
      '$entryCount entries | '
      'write=${_averageMicros(rawWriteWatch, samples)} us | '
      'entries()=${_averageMicros(entriesWatch, samples)} us | '
      'cleanup-select=${_averageMicros(cleanupWatch, samples)} us | '
      'managed-write+cleanup='
      '${_averageMicros(managedWriteWatch, samples)} us',
    );
  }
}

String _averageMicros(Stopwatch watch, int samples) {
  return (watch.elapsedMicroseconds / samples).toStringAsFixed(1);
}
