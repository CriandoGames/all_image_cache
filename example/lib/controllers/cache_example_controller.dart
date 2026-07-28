import 'dart:typed_data';

import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_observer/all_observer.dart';

class CacheExampleController {
  CacheExampleController({
    required this.manager,
    required Uint8List directLoadBytes,
  }) : _directLoadBytes = directLoadBytes;

  static const initialStatus =
      'Tap direct load to read bytes through the cache manager.';

  final ImageCacheManager manager;
  final Uint8List _directLoadBytes;

  final status = ObsString(initialStatus, name: 'cacheExample.status');

  var _isDisposed = false;

  Future<void> loadDirectly() async {
    final bytes = await manager.getBytes(
      BytesImageSource(_directLoadBytes, uniqueKey: 'example://direct-load'),
    );
    final stats = await manager.l2Stats();
    if (_isDisposed) return;

    status.value =
        'Loaded ${bytes.length} bytes. Disk cache: '
        '${stats.entryCount} entries, ${stats.totalSizeBytes} bytes.';
  }

  Future<void> clearCache() async {
    await manager.clear();
    final stats = await manager.l2Stats();
    if (_isDisposed) return;

    status.value =
        'Cache cleared. Disk cache: '
        '${stats.entryCount} entries, ${stats.totalSizeBytes} bytes.';
  }

  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    status.close();
  }
}
