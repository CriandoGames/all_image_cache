import 'dart:typed_data';

import '../models/image_source.dart';

/// Progress callback used while a source is being fetched.
///
/// PT-BR: callback de progresso usado enquanto uma fonte esta sendo buscada.
typedef FetchProgressCallback = void Function(int received, int? totalBytes);

/// Structured HTTP error used by the engine for policies such as negative
/// caching.
///
/// PT-BR: erro HTTP estruturado usado pela engine em politicas como cache
/// negativo.
class ImageHttpException implements Exception {
  const ImageHttpException(this.message, {required this.statusCode, this.uri});

  final String message;
  final int statusCode;
  final Uri? uri;

  @override
  String toString() => 'ImageHttpException($statusCode, $message, uri: $uri)';
}

/// Loads raw bytes from an [ImageSource].
///
/// The engine can receive multiple fetchers. [canFetch] decides which fetcher
/// handles each source.
///
/// PT-BR: carrega bytes crus de uma [ImageSource]. A engine pode ter varios
/// fetchers, e [canFetch] decide qual deles trata cada fonte.
abstract interface class ImageFetcher {
  bool canFetch(ImageSource source);

  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  });
}
