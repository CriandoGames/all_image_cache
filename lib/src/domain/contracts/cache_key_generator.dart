import '../models/image_source.dart';

/// Generates a stable cache key from an [ImageSource].
///
/// PT-BR: gera uma chave de cache estavel a partir de uma [ImageSource].
abstract interface class CacheKeyGenerator {
  String generate(ImageSource source);
}
