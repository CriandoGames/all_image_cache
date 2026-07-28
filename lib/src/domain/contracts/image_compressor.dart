import 'dart:typed_data';

/// Image compression options.
///
/// Kept intentionally small so custom compressors can evolve without locking
/// the public API to a specific implementation.
///
/// PT-BR: opcoes de compressao de imagem, mantidas pequenas de proposito.
class ImageCompressOptions {
  const ImageCompressOptions({
    this.quality = 80,
    this.maxWidth,
    this.maxHeight,
  });

  final int quality;
  final int? maxWidth;
  final int? maxHeight;
}

/// Compresses image bytes before they are written to cache.
///
/// Compression is optional. The default is [NoopImageCompressor].
///
/// PT-BR: comprime bytes antes de gravar no cache. E opcional.
abstract interface class ImageCompressor {
  Future<Uint8List> compress(Uint8List bytes, ImageCompressOptions options);
}

/// Compressor that returns the original bytes unchanged.
///
/// PT-BR: compressor nulo; devolve os bytes sem alterar.
class NoopImageCompressor implements ImageCompressor {
  const NoopImageCompressor();

  @override
  Future<Uint8List> compress(
    Uint8List bytes,
    ImageCompressOptions options,
  ) async =>
      bytes;
}
