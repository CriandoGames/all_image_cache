import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../hash/local_sha256.dart';

typedef AtomicWriteInstallHook = FutureOr<void> Function();

/// Armazenamento dos BYTES da imagem — deliberadamente separado do
/// metadado (ver [AllBoxImageCacheStore] pra entender o porquê). Um
/// arquivo por chave, dentro de [directoryPath].
abstract interface class BytesStorage {
  Future<Uint8List?> read(String key);

  Future<void> write(String key, Uint8List bytes);

  Future<void> delete(String key);

  Future<void> clear();
}

/// A staged file write that can preserve or restore the previous target.
abstract interface class AtomicBytesWrite {
  /// Installs the staged bytes as the visible target.
  Future<void> install();

  /// Finalizes a successful metadata commit and removes recovery artifacts.
  Future<void> commit();

  /// Restores the previous target, or removes a newly-created target.
  Future<void> rollback();
}

/// Optional stronger contract used by the production L2 store.
abstract interface class AtomicBytesStorage implements BytesStorage {
  Future<void> recover();

  Future<AtomicBytesWrite> beginWrite(String key, Uint8List bytes);
}

class InMemoryBytesStorage implements BytesStorage {
  final Map<String, Uint8List> _data = <String, Uint8List>{};

  @override
  Future<Uint8List?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, Uint8List bytes) async {
    _data[key] = bytes;
  }

  @override
  Future<void> delete(String key) async {
    _data.remove(key);
  }

  @override
  Future<void> clear() async {
    _data.clear();
  }
}

/// Implementação padrão: `dart:io` puro, um arquivo por chave.
///
/// [directoryPath] é sempre explícito, na mesma filosofia de design do
/// `all_box` (que nunca resolve `path_provider` internamente) — quem monta
/// a configuração da lib (etapa 5) decide o diretório e passa pronto aqui.
class FileBytesStorage implements AtomicBytesStorage {
  FileBytesStorage(this.directoryPath, {AtomicWriteInstallHook? beforeInstall})
      : _beforeInstall = beforeInstall;

  final String directoryPath;
  final AtomicWriteInstallHook? _beforeInstall;
  Future<void>? _recovery;
  static int _uniqueId = 0;

  File _fileFor(String key) {
    final fileName = '${localSha256Hex(utf8.encode(key))}.blob';
    return File('$directoryPath${Platform.pathSeparator}$fileName');
  }

  @override
  Future<Uint8List?> read(String key) async {
    await recover();
    final file = _fileFor(key);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Future<void> write(String key, Uint8List bytes) async {
    final transaction = await beginWrite(key, bytes);
    try {
      await transaction.install();
      await transaction.commit();
    } catch (_) {
      await transaction.rollback();
      rethrow;
    }
  }

  @override
  Future<AtomicBytesWrite> beginWrite(String key, Uint8List bytes) async {
    await recover();
    final target = _fileFor(key);
    await target.parent.create(recursive: true);
    final suffix = '${DateTime.now().microsecondsSinceEpoch}-${_uniqueId++}';
    final temporary = File('${target.path}.tmp-$suffix');
    final backup = File('${target.path}.bak-$suffix');
    final marker = File('${target.path}.txn-$suffix');
    await temporary.writeAsBytes(bytes, flush: true);
    return _FileAtomicBytesWrite(
      target: target,
      temporary: temporary,
      backup: backup,
      marker: marker,
      beforeInstall: _beforeInstall,
    );
  }

  @override
  Future<void> recover() {
    return _recovery ??= _recoverOrphans();
  }

  Future<void> _recoverOrphans() async {
    final directory = Directory(directoryPath);
    if (!await directory.exists()) {
      await directory.create(recursive: true);
      return;
    }

    final backupsByTarget = <String, List<File>>{};
    final pendingMarkersByTarget = <String, List<File>>{};
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final path = entity.path;
      final temporaryMarker = path.indexOf('.blob.tmp-');
      if (temporaryMarker >= 0) {
        await _deleteBestEffort(entity);
        continue;
      }
      final transactionMarker = path.indexOf('.blob.txn-');
      if (transactionMarker >= 0) {
        final targetPath = path.substring(
          0,
          transactionMarker + '.blob'.length,
        );
        pendingMarkersByTarget
            .putIfAbsent(targetPath, () => <File>[])
            .add(entity);
        continue;
      }
      final backupMarker = path.indexOf('.blob.bak-');
      if (backupMarker < 0) continue;
      final targetPath = path.substring(0, backupMarker + '.blob'.length);
      backupsByTarget.putIfAbsent(targetPath, () => <File>[]).add(entity);
    }

    // A transaction marker is written before the target is mutated and is
    // removed only after metadata has been durably persisted. Its presence
    // after a restart means that bytes and metadata may describe different
    // generations. Invalidate the bytes instead of guessing based on size.
    for (final entry in pendingMarkersByTarget.entries) {
      await _deleteBestEffort(File(entry.key));
      for (final backup
          in backupsByTarget.remove(entry.key) ?? const <File>[]) {
        await _deleteBestEffort(backup);
      }
      for (final marker in entry.value) {
        await _deleteBestEffort(marker);
      }
    }

    // Backups without a transaction marker were produced by the pre-marker
    // layout. Keep its conservative legacy recovery behavior.
    for (final entry in backupsByTarget.entries) {
      final target = File(entry.key);
      final backups = entry.value;
      if (!await target.exists() && backups.isNotEmpty) {
        backups.sort((a, b) {
          final aModified = a.statSync().modified;
          final bModified = b.statSync().modified;
          return bModified.compareTo(aModified);
        });
        try {
          await backups.first.rename(target.path);
        } on FileSystemException {
          // A failed recovery remains a cold miss. Never expose the backup
          // under a logical cache-key lookup.
        }
      }
      if (await target.exists()) {
        for (final backup in backups) {
          if (await backup.exists()) await _deleteBestEffort(backup);
        }
      }
    }
  }

  @override
  Future<void> delete(String key) async {
    await recover();
    final file = _fileFor(key);
    if (await file.exists()) await file.delete();
    final directory = file.parent;
    if (!await directory.exists()) return;
    final fileName = file.uri.pathSegments.last;
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (name.startsWith('$fileName.tmp-') ||
          name.startsWith('$fileName.bak-') ||
          name.startsWith('$fileName.txn-')) {
        await _deleteBestEffort(entity);
      }
    }
  }

  @override
  Future<void> clear() async {
    final dir = Directory(directoryPath);
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    await dir.create(recursive: true);
  }
}

class _FileAtomicBytesWrite implements AtomicBytesWrite {
  _FileAtomicBytesWrite({
    required this.target,
    required this.temporary,
    required this.backup,
    required this.marker,
    required this.beforeInstall,
  });

  final File target;
  final File temporary;
  final File backup;
  final File marker;
  final AtomicWriteInstallHook? beforeInstall;
  bool _started = false;
  bool _installed = false;
  bool _completed = false;
  bool _hadPreviousTarget = false;

  @override
  Future<void> install() async {
    if (_installed) return;
    if (_completed) {
      throw StateError('Atomic bytes write is already completed.');
    }

    await beforeInstall?.call();
    await marker.writeAsBytes(const <int>[], flush: true);
    _started = true;
    try {
      _hadPreviousTarget = await target.exists();
      if (_hadPreviousTarget) {
        await target.rename(backup.path);
      }
      await temporary.rename(target.path);
      _installed = true;
    } catch (_) {
      if (_hadPreviousTarget &&
          await backup.exists() &&
          !await target.exists()) {
        await backup.rename(target.path);
      }
      rethrow;
    }
  }

  @override
  Future<void> commit() async {
    if (_completed) return;
    if (!_installed) {
      throw StateError('Atomic bytes write must be installed before commit.');
    }
    _completed = true;
    // Removing the marker is the blob transaction's commit point. Metadata is
    // already durable when this method is called.
    await _deleteBestEffort(marker);
    await _deleteBestEffort(temporary);
    await _deleteBestEffort(backup);
  }

  @override
  Future<void> rollback() async {
    if (_completed) return;
    _completed = true;
    await _deleteBestEffort(temporary);

    if (!_started) {
      await _deleteBestEffort(marker);
      return;
    }

    if (_installed) {
      if (_hadPreviousTarget && await backup.exists()) {
        await _deleteBestEffort(target);
        await backup.rename(target.path);
      } else {
        await _deleteBestEffort(target);
        await _deleteBestEffort(backup);
      }
    } else if (_hadPreviousTarget &&
        await backup.exists() &&
        !await target.exists()) {
      await backup.rename(target.path);
    } else if (!_hadPreviousTarget) {
      await _deleteBestEffort(target);
      await _deleteBestEffort(backup);
    }

    await _deleteBestEffort(backup);
    // Clear the marker last: until rollback is complete, restart recovery must
    // continue to treat the blob generation as ambiguous.
    await _deleteBestEffort(marker);
  }
}

Future<void> _deleteBestEffort(File file) async {
  try {
    if (await file.exists()) await file.delete();
  } on FileSystemException {
    // Recovery artifacts never participate in normal cache-key reads. A later
    // recover() call can retry cleanup.
  }
}
