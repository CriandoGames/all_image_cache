import 'package:all_box/all_box.dart';

import 'box_port.dart';

/// Metadata adapter backed by `all_box 1.x`.
///
/// Image bytes are deliberately stored as individual blob files; this adapter
/// keeps only small JSON-encodable records such as size, timestamps and ETag.
///
/// Writes that change entry identity use `writeAndSave()`. Their Future only
/// completes after AllBox's write-ahead + atomic-rename pipeline, without
/// forcing the stronger fsync tier for every image. Delete and clear use the
/// strongest flush operation currently exposed for those mutations.
///
/// `touchedAt` updates use [putOptimistic], preserving debounce/coalescing.
/// Their asynchronous failures are reported through the `onPersistenceError`
/// callback installed by `AllImageCache.init`.
class AllBoxMetadataPort implements OptimisticBoxPort<Map<String, dynamic>> {
  AllBoxMetadataPort(this._box);

  final AllBox _box;

  @override
  Future<Map<String, dynamic>?> get(String key) async {
    return _box.read<Map<String, dynamic>>(key);
  }

  @override
  Future<void> put(String key, Map<String, dynamic> value) async {
    final hadPrevious = _box.hasData(key);
    final previous = _box.read<Map<String, dynamic>>(key);
    try {
      await _box.writeAndSave(key, value);
    } catch (_) {
      if (hadPrevious && previous != null) {
        _box.write(key, previous);
      } else {
        _box.remove(key);
      }
      rethrow;
    }
  }

  @override
  Future<void> putOptimistic(String key, Map<String, dynamic> value) async {
    _box.write(key, value);
  }

  @override
  Future<void> delete(String key) async {
    final hadPrevious = _box.hasData(key);
    final previous = _box.read<Map<String, dynamic>>(key);
    _box.remove(key);
    try {
      await _box.flushNow();
    } catch (_) {
      if (hadPrevious && previous != null) {
        _box.write(key, previous);
      }
      rethrow;
    }
  }

  @override
  Future<void> clear() async {
    final previous = <String, dynamic>{
      for (final key in _box.getKeys()) key: _box.read<dynamic>(key),
    };
    _box.erase();
    try {
      await _box.flushNow();
    } catch (_) {
      for (final entry in previous.entries) {
        _box.write(entry.key, entry.value);
      }
      rethrow;
    }
  }

  @override
  Future<List<String>> keys() async {
    return _box.getKeys().toList();
  }
}
