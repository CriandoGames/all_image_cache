import 'dart:typed_data';

/// Describes where image bytes should be loaded from.
///
/// PT-BR: representa de onde uma imagem deve ser obtida.
sealed class ImageSource {
  const ImageSource();
}

/// Image loaded from an absolute HTTP/HTTPS URL.
///
/// Headers are part of equality and cache-key generation, so authenticated
/// requests with different headers do not accidentally share cached bytes.
///
/// PT-BR: imagem carregada por HTTP/HTTPS. Os headers fazem parte da igualdade
/// e da chave de cache para evitar reutilizacao indevida em URLs autenticadas.
class NetworkImageSource extends ImageSource {
  NetworkImageSource(this.url, {Map<String, String>? headers})
    : headers = headers == null
          ? null
          : Map<String, String>.unmodifiable(headers);

  final String url;
  final Map<String, String>? headers;

  @override
  bool operator ==(Object other) =>
      other is NetworkImageSource &&
      other.url == url &&
      _headersEqual(other.headers, headers);

  @override
  int get hashCode => Object.hash(url, _headersHash(headers));
}

/// Image already present on the local file system.
///
/// PT-BR: imagem ja presente em disco, fora do cache gerenciado pela lib.
class FileImageSource extends ImageSource {
  const FileImageSource(this.path);

  final String path;

  @override
  bool operator ==(Object other) =>
      other is FileImageSource && other.path == path;

  @override
  int get hashCode => path.hashCode;
}

/// Image bytes already available in memory.
///
/// PT-BR: imagem ja disponivel em memoria, por exemplo bytes crus ou base64
/// decodificado.
class BytesImageSource extends ImageSource {
  const BytesImageSource(this.bytes, {required this.uniqueKey});

  final Uint8List bytes;

  /// Stable caller-provided key used to identify these bytes in the cache.
  ///
  /// PT-BR: chave estavel fornecida pelo app, ja que bytes em memoria nao tem
  /// URL/path natural.
  final String uniqueKey;

  @override
  bool operator ==(Object other) =>
      other is BytesImageSource && other.uniqueKey == uniqueKey;

  @override
  int get hashCode => uniqueKey.hashCode;
}

bool _headersEqual(Map<String, String>? a, Map<String, String>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  for (final entry in a.entries) {
    if (b[entry.key] != entry.value) return false;
  }
  return true;
}

int _headersHash(Map<String, String>? headers) {
  if (headers == null || headers.isEmpty) return 0;
  final sortedEntries = headers.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  return Object.hashAll(
    sortedEntries.map((entry) => Object.hash(entry.key, entry.value)),
  );
}
