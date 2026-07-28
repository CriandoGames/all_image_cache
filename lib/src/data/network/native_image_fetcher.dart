import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../domain/domain.dart';

/// Fetcher padrao pra [NetworkImageSource], usando `package:http`.
class NativeNetworkFetcher implements ImageFetcher {
  NativeNetworkFetcher({
    http.Client? client,
    this.timeout,
    this.maxDownloadBytes,
  }) : assert(maxDownloadBytes == null || maxDownloadBytes >= 0),
       _client = client ?? http.Client();

  final http.Client _client;
  final Duration? timeout;
  final int? maxDownloadBytes;

  @override
  bool canFetch(ImageSource source) => source is NetworkImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    if (source is! NetworkImageSource) {
      throw ArgumentError(
        'NativeNetworkFetcher so sabe buscar NetworkImageSource, recebeu ${source.runtimeType}',
      );
    }

    final uri = Uri.parse(source.url);
    if (!uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw ArgumentError(
        'NetworkImageSource precisa ser uma URL http/https absoluta',
      );
    }

    final request = http.Request('GET', uri);
    request.headers.addAll(source.headers ?? const <String, String>{});

    final http.StreamedResponse response;
    try {
      final responseFuture = _client.send(request);
      response = timeout == null
          ? await responseFuture
          : await responseFuture.timeout(timeout!);
    } on TimeoutException {
      final configuredTimeout = timeout;
      if (configuredTimeout == null) rethrow;
      throw ImageNetworkTimeoutException(configuredTimeout);
    } on http.ClientException catch (error) {
      throw ImageNetworkException(cause: error);
    } on SocketException catch (error) {
      throw ImageNetworkException(cause: error);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final safeOrigin = Uri(
        scheme: uri.scheme,
        host: uri.host,
        port: uri.hasPort ? uri.port : null,
      );
      throw ImageHttpException(
        'Network image request returned ${response.statusCode}',
        statusCode: response.statusCode,
        uri: safeOrigin,
      );
    }

    final total = response.contentLength;
    final maxBytes = maxDownloadBytes;
    if (maxBytes != null && total != null && total > maxBytes) {
      throw ImageDownloadTooLargeException(
        maxBytes: maxBytes,
        receivedBytes: total,
      );
    }
    final builder = BytesBuilder(copy: false);
    var received = 0;

    try {
      final stream = timeout == null
          ? response.stream
          : response.stream.timeout(timeout!);
      await for (final chunk in stream) {
        received += chunk.length;
        if (maxBytes != null && received > maxBytes) {
          throw ImageDownloadTooLargeException(
            maxBytes: maxBytes,
            receivedBytes: received,
          );
        }
        builder.add(chunk);
        onProgress?.call(received, total);
      }
    } on TimeoutException {
      final configuredTimeout = timeout;
      if (configuredTimeout == null) rethrow;
      throw ImageNetworkTimeoutException(configuredTimeout);
    } on http.ClientException catch (error) {
      throw ImageNetworkException(cause: error);
    } on SocketException catch (error) {
      throw ImageNetworkException(cause: error);
    }

    return builder.takeBytes();
  }

  void close() => _client.close();
}

/// Fetcher padrao pra [FileImageSource] - le do sistema de arquivos local.
class NativeFileFetcher implements ImageFetcher {
  const NativeFileFetcher();

  @override
  bool canFetch(ImageSource source) => source is FileImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    if (source is! FileImageSource) {
      throw ArgumentError(
        'NativeFileFetcher so sabe buscar FileImageSource, recebeu ${source.runtimeType}',
      );
    }
    final file = File(source.path);
    final bytes = await file.readAsBytes();
    onProgress?.call(bytes.length, bytes.length);
    return bytes;
  }
}

/// Fetcher padrao pra [BytesImageSource] - devolve bytes ja fornecidos.
class BytesPassthroughFetcher implements ImageFetcher {
  const BytesPassthroughFetcher();

  @override
  bool canFetch(ImageSource source) => source is BytesImageSource;

  @override
  Future<Uint8List> fetch(
    ImageSource source, {
    FetchProgressCallback? onProgress,
  }) async {
    if (source is! BytesImageSource) {
      throw ArgumentError(
        'BytesPassthroughFetcher so sabe buscar BytesImageSource, recebeu ${source.runtimeType}',
      );
    }
    onProgress?.call(source.bytes.length, source.bytes.length);
    return source.bytes;
  }
}
