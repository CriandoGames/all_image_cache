import 'package:all_validations_br/all_validations_br.dart';

import '../../domain/domain.dart';

/// [CacheKeyGenerator] backed by `all_validations_br` UUID v5 generation.
///
/// UUID v5 is deterministic: the same namespace and source produce the same
/// cache key across app runs.
///
/// PT-BR: gerador de chave baseado em UUID v5 do `all_validations_br`.
class AllValidationsKeyGenerator implements CacheKeyGenerator {
  AllValidationsKeyGenerator({String? namespace})
    : _namespace = namespace ?? _defaultNamespace;

  final String _namespace;

  /// Fixed default namespace used by this package.
  ///
  /// PT-BR: namespace fixo usado por esta package.
  static const _defaultNamespace = '2e2c9f1a-7f4b-4b7e-9b0a-5a6f7d4e5c3b';

  @override
  String generate(ImageSource source) {
    final raw = switch (source) {
      NetworkImageSource(:final url, :final headers) =>
        'network:$url${_headersSuffix(headers)}',
      FileImageSource(:final path) => 'file:$path',
      BytesImageSource(:final uniqueKey) => 'bytes:$uniqueKey',
    };
    return HelperUtil.generateUUIDv5(_namespace, raw);
  }
}

String _headersSuffix(Map<String, String>? headers) {
  if (headers == null || headers.isEmpty) return '';
  final entries = headers.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  final encoded = entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('&');
  return '|headers:$encoded';
}
