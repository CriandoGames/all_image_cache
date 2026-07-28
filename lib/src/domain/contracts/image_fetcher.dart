import 'dart:typed_data';

import '../models/image_source.dart';

/// Progress callback used while a source is being fetched.
///
/// PT-BR: callback de progresso usado enquanto uma fonte esta sendo buscada.
typedef FetchProgressCallback = void Function(int received, int? totalBytes);

/// Structured HTTP error used by the engine for policies such as negative
/// caching.
///
/// This exception type and its public fields are stable for the 1.x line.
/// Diagnostic message and [toString] formatting are not.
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

/// Thrown when a network image exceeds its configured byte limit.
///
/// This exception type and its public fields are stable for the 1.x line.
class ImageDownloadTooLargeException implements Exception {
  const ImageDownloadTooLargeException({
    required this.maxBytes,
    required this.receivedBytes,
  });

  final int maxBytes;
  final int receivedBytes;

  @override
  String toString() => 'ImageDownloadTooLargeException(maxBytes: $maxBytes, '
      'receivedBytes: $receivedBytes)';
}

/// Thrown when a configured network timeout elapses.
///
/// This exception type and [timeout] are stable for the 1.x line.
class ImageNetworkTimeoutException implements Exception {
  const ImageNetworkTimeoutException(this.timeout);

  final Duration timeout;

  @override
  String toString() => 'ImageNetworkTimeoutException(timeout: $timeout)';
}

/// Thrown when the HTTP transport fails before a valid response is available.
///
/// The original transport error is deliberately not rendered by [toString],
/// because third-party client errors may contain a sensitive request URL.
/// This exception type, [cause], and that redaction guarantee are stable for
/// the 1.x line.
class ImageNetworkException implements Exception {
  const ImageNetworkException({this.cause});

  final Object? cause;

  @override
  String toString() => 'ImageNetworkException(transport failure)';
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
