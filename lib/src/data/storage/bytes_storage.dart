import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../hash/local_sha256.dart';

/// Armazenamento dos BYTES da imagem — deliberadamente separado do
/// metadado (ver [AllBoxImageCacheStore] pra entender o porquê). Um
/// arquivo por chave, dentro de [directoryPath].
abstract interface class BytesStorage {
  Future<Uint8List?> read(String key);

  Future<void> write(String key, Uint8List bytes);

  Future<void> delete(String key);

  Future<void> clear();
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
class FileBytesStorage implements BytesStorage {
  FileBytesStorage(this.directoryPath);

  final String directoryPath;

  File _fileFor(String key) {
    final fileName = '${localSha256Hex(utf8.encode(key))}.blob';
    return File('$directoryPath${Platform.pathSeparator}$fileName');
  }

  @override
  Future<Uint8List?> read(String key) async {
    final file = _fileFor(key);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Future<void> write(String key, Uint8List bytes) async {
    final file = _fileFor(key);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }

  @override
  Future<void> delete(String key) async {
    final file = _fileFor(key);
    if (await file.exists()) await file.delete();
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
