import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../config/all_image_cache.dart';
import '../domain/domain.dart';
import '../engine/image_cache_manager.dart';
import 'ready_image_cross_fade.dart';

/// Builds the placeholder displayed while bytes are loading.
///
/// PT-BR: Builder de placeholder — mostrado enquanto a imagem carrega.
typedef CachedImagePlaceholderBuilder = Widget Function(BuildContext context);

/// Builds the error widget displayed when fetch or decode fails.
///
/// PT-BR: Builder de erro — mostrado se o fetch/decodificação falhar.
typedef CachedImageErrorBuilder =
    Widget Function(BuildContext context, Object error);

/// Builds a custom widget from the resolved [ImageProvider].
///
/// The builder is called only after the provider publishes its first decoded
/// frame, so `Container`/`DecorationImage` compositions use the same safe
/// placeholder and crossfade timing as the default [Image].
///
/// PT-BR: Builder alternativo pra quando o app quer controlar o `Container`/
/// `DecorationImage` em volta da imagem, em vez do `Image` padrão.
typedef CachedImageBuilder =
    Widget Function(BuildContext context, ImageProvider provider);

/// Cached raster image widget for PNG, JPEG, WebP, GIF, BMP, and other formats
/// supported by Flutter's image decoder.
///
/// Use [CachedSvgImage] for SVG.
///
/// PT-BR: Widget de imagem cacheada, com placeholder/erro configuráveis e
/// transição de fade-in opcional entre o placeholder e a imagem carregada.
///
/// Não conhece `all_box`, `http` nem `all_image_compress` — só fala com
/// [ImageCacheManager] (via [AllImageCache.instance] por padrão, ou um
/// [manager] customizado).
class CachedImage extends StatefulWidget {
  const CachedImage({
    super.key,
    required this.source,
    this.manager,
    this.ttl,
    this.width,
    this.height,
    this.cacheWidth,
    this.cacheHeight,
    this.fit,
    this.alignment = Alignment.center,
    this.placeholderBuilder,
    this.errorBuilder,
    this.imageBuilder,
    this.fadeInDuration = const Duration(milliseconds: 300),
    this.fadeOutDuration,
    this.fadeInCurve = Curves.easeIn,
    this.fadeOutCurve = Curves.linear,
  });

  CachedImage.network(
    String url, {
    super.key,
    Map<String, String>? headers,
    this.manager,
    this.ttl,
    this.width,
    this.height,
    this.cacheWidth,
    this.cacheHeight,
    this.fit,
    this.alignment = Alignment.center,
    this.placeholderBuilder,
    this.errorBuilder,
    this.imageBuilder,
    this.fadeInDuration = const Duration(milliseconds: 300),
    this.fadeOutDuration,
    this.fadeInCurve = Curves.easeIn,
    this.fadeOutCurve = Curves.linear,
  }) : source = NetworkImageSource(url, headers: headers);

  CachedImage.file(
    String path, {
    super.key,
    this.manager,
    this.ttl,
    this.width,
    this.height,
    this.cacheWidth,
    this.cacheHeight,
    this.fit,
    this.alignment = Alignment.center,
    this.placeholderBuilder,
    this.errorBuilder,
    this.imageBuilder,
    this.fadeInDuration = const Duration(milliseconds: 300),
    this.fadeOutDuration,
    this.fadeInCurve = Curves.easeIn,
    this.fadeOutCurve = Curves.linear,
  }) : source = FileImageSource(path);

  CachedImage.memory(
    Uint8List bytes, {
    required String uniqueKey,
    super.key,
    this.manager,
    this.ttl,
    this.width,
    this.height,
    this.cacheWidth,
    this.cacheHeight,
    this.fit,
    this.alignment = Alignment.center,
    this.placeholderBuilder,
    this.errorBuilder,
    this.imageBuilder,
    this.fadeInDuration = const Duration(milliseconds: 300),
    this.fadeOutDuration,
    this.fadeInCurve = Curves.easeIn,
    this.fadeOutCurve = Curves.linear,
  }) : source = BytesImageSource(bytes, uniqueKey: uniqueKey);

  final ImageSource source;

  /// `null` = usa [AllImageCache.instance].
  final ImageCacheManager? manager;

  /// Optional positive-cache TTL for this image.
  ///
  /// `null` delegates to the manager policy. If the manager also has no TTL
  /// policy, the image does not expire by time.
  final Duration? ttl;

  final double? width;
  final double? height;
  final int? cacheWidth;
  final int? cacheHeight;
  final BoxFit? fit;
  final AlignmentGeometry alignment;

  final CachedImagePlaceholderBuilder? placeholderBuilder;
  final CachedImageErrorBuilder? errorBuilder;
  final CachedImageBuilder? imageBuilder;

  /// Duração do crossfade entre placeholder e imagem carregada.
  /// `Duration.zero` desliga a transição — a imagem só "aparece seca".
  final Duration fadeInDuration;

  /// Duration of the placeholder fade-out.
  ///
  /// When omitted, [fadeInDuration] is used for backwards compatibility.
  final Duration? fadeOutDuration;

  final Curve fadeInCurve;
  final Curve fadeOutCurve;

  @override
  State<CachedImage> createState() => _CachedImageState();
}

class _CachedImageState extends State<CachedImage> {
  late Future<Uint8List> _future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant CachedImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source ||
        oldWidget.manager != widget.manager ||
        oldWidget.ttl != widget.ttl) {
      _load();
    }
  }

  void _load() {
    final manager = widget.manager ?? AllImageCache.instance;
    _future = manager.getBytes(widget.source, ttl: widget.ttl);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(future: _future, builder: _childFor);
  }

  Widget _childFor(BuildContext context, AsyncSnapshot<Uint8List> snapshot) {
    if (snapshot.hasError) {
      return _error(context, snapshot.error!);
    }

    if (snapshot.connectionState == ConnectionState.done && snapshot.hasData) {
      final provider = MemoryImage(snapshot.data!);
      final effectiveProvider = ResizeImage.resizeIfNeeded(
        widget.cacheWidth,
        widget.cacheHeight,
        provider,
      );
      return Image(
        image: effectiveProvider,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        alignment: widget.alignment,
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (frame == null) return _placeholder(context);

          final image = KeyedSubtree(
            key: ValueKey<(String, ImageSource)>(('image', widget.source)),
            child:
                widget.imageBuilder?.call(context, effectiveProvider) ?? child,
          );
          return _crossFadeFromPlaceholder(context, image);
        },
        errorBuilder: (context, error, stackTrace) {
          final manager = widget.manager ?? AllImageCache.instance;
          unawaited(
            _evictAfterDecodeFailure(manager, widget.source, snapshot.data!),
          );
          return _error(context, error);
        },
      );
    }

    return _placeholder(context);
  }

  Widget _placeholder(BuildContext context) {
    return KeyedSubtree(
      key: ValueKey<(String, ImageSource)>(('placeholder', widget.source)),
      child:
          widget.placeholderBuilder?.call(context) ??
          SizedBox(width: widget.width, height: widget.height),
    );
  }

  Widget _error(BuildContext context, Object error) {
    return KeyedSubtree(
      key: ValueKey<(String, ImageSource)>(('error', widget.source)),
      child:
          widget.errorBuilder?.call(context, error) ??
          SizedBox(width: widget.width, height: widget.height),
    );
  }

  Widget _crossFadeFromPlaceholder(BuildContext context, Widget image) {
    final fadeOutDuration = widget.fadeOutDuration ?? widget.fadeInDuration;
    if (widget.fadeInDuration == Duration.zero &&
        fadeOutDuration == Duration.zero) {
      return image;
    }

    return ReadyImageCrossFade(
      key: ValueKey<(String, ImageSource)>(('crossfade', widget.source)),
      image: image,
      placeholder: _placeholder(context),
      fadeInDuration: widget.fadeInDuration,
      fadeOutDuration: fadeOutDuration,
      fadeInCurve: widget.fadeInCurve,
      fadeOutCurve: widget.fadeOutCurve,
    );
  }
}

Future<void> _evictAfterDecodeFailure(
  ImageCacheManager manager,
  ImageSource source,
  Uint8List failedBytes,
) async {
  try {
    await manager.evictSourceIfCurrent(source, failedBytes: failedBytes);
  } catch (_) {
    // Preserve the original decode error presented by the widget.
  }
}
