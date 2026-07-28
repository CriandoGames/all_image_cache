import 'dart:async';

import 'package:all_image_cache/all_image_cache.dart';
import 'package:all_image_cache/src/data/data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  test(
    'external TimeoutException is not masked when timeout is disabled',
    () async {
      final fetcher = NativeNetworkFetcher(
        client: _StubClient(
          (_) => Future<http.StreamedResponse>.error(
            TimeoutException('custom timeout'),
          ),
        ),
      );

      Object? captured;
      try {
        await fetcher.fetch(
          NetworkImageSource('https://example.test/timeout.png'),
        );
      } catch (error) {
        captured = error;
      } finally {
        fetcher.close();
      }

      expect(
        captured,
        anyOf(isA<TimeoutException>(), isA<ImageNetworkTimeoutException>()),
      );
      expect(
        captured.toString(),
        isNot(contains('Null check operator used on a null value')),
      );
    },
  );

  test('invalid URL errors do not expose sensitive path or query', () async {
    final fetcher = NativeNetworkFetcher(
      client: _StubClient((_) async {
        fail('invalid URL must fail before the client is called');
      }),
    );

    Object? captured;
    try {
      await fetcher.fetch(
        NetworkImageSource(
          'ftp://example.com/private/avatar.png?token=secret-value',
        ),
      );
    } catch (error) {
      captured = error;
    } finally {
      fetcher.close();
    }

    expect(captured, isA<ArgumentError>());
    expect(captured.toString(), isNot(contains('secret-value')));
    expect(captured.toString(), isNot(contains('/private/avatar.png')));
  });
}

class _StubClient extends http.BaseClient {
  _StubClient(this.handler);

  final Future<http.StreamedResponse> Function(http.BaseRequest request)
      handler;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    return handler(request);
  }
}
