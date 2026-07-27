import '../../domain/domain.dart';

/// Pure `String -> String` function used to derive a cache key.
///
/// PT-BR: funcao pura `String -> String` usada para derivar chave de cache.
typedef HashFunction = String Function(String input);

/// Local [CacheKeyGenerator] implementation based on a deterministic hash.
///
/// It includes the source kind and network headers, so authenticated URLs do
/// not accidentally share cache entries.
///
/// PT-BR: implementacao local de [CacheKeyGenerator], baseada em hash
/// deterministico e incluindo headers de rede na chave.
class ValidationKeyGenerator implements CacheKeyGenerator {
  ValidationKeyGenerator({HashFunction? hash}) : _hash = hash ?? _fnv1aHex;

  final HashFunction _hash;

  @override
  String generate(ImageSource source) {
    final raw = switch (source) {
      NetworkImageSource(:final url, :final headers) =>
        'network:$url${_headersSuffix(headers)}',
      FileImageSource(:final path) => 'file:$path',
      BytesImageSource(:final uniqueKey) => 'bytes:$uniqueKey',
    };
    return _hash(raw);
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

String _fnv1aHex(String input) {
  var hash = _fnvOffsetBasis;
  for (final byte in input.codeUnits) {
    hash ^= BigInt.from(byte);
    hash = (hash * _fnvPrime) & _uint64Mask;
  }
  return hash.toRadixString(16).padLeft(16, '0');
}

final _fnvOffsetBasis = BigInt.parse('cbf29ce484222325', radix: 16);
final _fnvPrime = BigInt.parse('100000001b3', radix: 16);
final _uint64Mask = BigInt.parse('ffffffffffffffff', radix: 16);
