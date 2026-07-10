import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../config/all_image_cache.dart';
import '../domain/domain.dart';
import '../engine/image_cache_manager.dart';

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
    this.fadeInCurve = Curves.easeIn,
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
    this.fadeInCurve = Curves.easeIn,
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
    this.fadeInCurve = Curves.easeIn,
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
    this.fadeInCurve = Curves.easeIn,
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
  final Curve fadeInCurve;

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
    return FutureBuilder<Uint8List>(
      future: _future,
      builder: (context, snapshot) {
        final child = _childFor(context, snapshot);

        if (widget.fadeInDuration == Duration.zero) return child;

        return AnimatedSwitcher(
          duration: widget.fadeInDuration,
          switchInCurve: widget.fadeInCurve,
          child: child,
        );
      },
    );
  }

  Widget _childFor(BuildContext context, AsyncSnapshot<Uint8List> snapshot) {
    if (snapshot.hasError) {
      return KeyedSubtree(
        key: const ValueKey('all_image_cache_error'),
        child:
            widget.errorBuilder?.call(context, snapshot.error!) ??
            SizedBox(width: widget.width, height: widget.height),
      );
    }

    if (snapshot.connectionState == ConnectionState.done && snapshot.hasData) {
      final provider = MemoryImage(snapshot.data!);
      final effectiveProvider = ResizeImage.resizeIfNeeded(
        widget.cacheWidth,
        widget.cacheHeight,
        provider,
      );
      return KeyedSubtree(
        key: const ValueKey('all_image_cache_image'),
        child:
            widget.imageBuilder?.call(context, effectiveProvider) ??
            Image(
              image: effectiveProvider,
              width: widget.width,
              height: widget.height,
              fit: widget.fit,
              alignment: widget.alignment,
              errorBuilder: widget.errorBuilder == null
                  ? null
                  : (context, error, stackTrace) {
                      return widget.errorBuilder!(context, error);
                    },
            ),
      );
    }

    return KeyedSubtree(
      key: const ValueKey('all_image_cache_placeholder'),
      child:
          widget.placeholderBuilder?.call(context) ??
          SizedBox(width: widget.width, height: widget.height),
    );
  }
}
