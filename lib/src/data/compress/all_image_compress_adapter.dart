import 'dart:typed_data';

import 'package:all_image_compress/all_image_compress.dart' as aic;

import '../../domain/domain.dart';

/// Adapter de produção sobre `all_image_compress`. A biblioteca roda a
/// compressão em `Isolate` por baixo (`fromBytes`), então nunca bloqueia a
/// UI thread — seguro de chamar durante scroll/animação.
///
/// Aplicado pela engine ANTES de gravar no L2 (ver etapa 4): busca os bytes
/// originais, comprime, só então persiste — o cache em disco já nasce leve.
/// Os bytes originais nunca são gravados quando um compressor está
/// configurado.
class AllImageCompressAdapter implements ImageCompressor {
  const AllImageCompressAdapter();

  @override
  Future<Uint8List> compress(
    Uint8List bytes,
    ImageCompressOptions options,
  ) async {
    final result = await aic.AllImageCompress.fromBytes(
      bytes: bytes,
      config: aic.CompressConfig(
        quality: options.quality,
        maxWidth: options.maxWidth,
        maxHeight: options.maxHeight,
      ),
    );
    return result.bytes;
  }
}
