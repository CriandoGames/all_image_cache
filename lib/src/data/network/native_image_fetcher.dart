import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../domain/domain.dart';

/// Fetcher padrao pra [NetworkImageSource], usando `package:http`.
class NativeNetworkFetcher implements ImageFetcher {
  NativeNetworkFetcher({http.Client? client})
    : _client = client ?? http.Client();

  final http.Client _client;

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
      throw ArgumentError.value(
        source.url,
        'url',
        'NetworkImageSource precisa ser uma URL http/https absoluta',
      );
    }

    final request = http.Request('GET', uri);
    request.headers.addAll(source.headers ?? const <String, String>{});

    final response = await _client.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ImageHttpException(
        'GET ${source.url} retornou ${response.statusCode}',
        statusCode: response.statusCode,
        uri: uri,
      );
    }

    final total = response.contentLength;
    final builder = BytesBuilder(copy: false);
    var received = 0;

    await for (final chunk in response.stream) {
      builder.add(chunk);
      received += chunk.length;
      onProgress?.call(received, total);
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
