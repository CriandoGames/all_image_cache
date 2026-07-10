import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../config/all_image_cache.dart';
import '../domain/domain.dart';
import '../engine/image_cache_manager.dart';
import 'cached_image.dart';

/// Builds a custom widget from cached SVG bytes.
///
/// PT-BR: Builder alternativo para quem quer controlar a renderizacao SVG depois
/// que os bytes ja foram obtidos pelo cache.
typedef CachedSvgBuilder =
    Widget Function(BuildContext context, Uint8List bytes);

/// Cached SVG widget backed by the same cache engine as [CachedImage].
///
/// It renders through `flutter_svg` instead of Flutter's raster decoder.
///
/// PT-BR: Widget de SVG cacheado.
///
/// Usa a mesma engine de cache de [CachedImage], mas renderiza os bytes com
/// `flutter_svg` em vez de passar pelo decoder raster do Flutter.
class CachedSvgImage extends StatefulWidget {
  const CachedSvgImage({
    super.key,
    required this.source,
    this.manager,
    this.ttl,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
    this.placeholderBuilder,
    this.errorBuilder,
    this.svgBuilder,
    this.fadeInDuration = const Duration(milliseconds: 300),
    this.fadeInCurve = Curves.easeIn,
  });

  CachedSvgImage.network(
    String url, {
    super.key,
    Map<String, String>? headers,
    this.manager,
    this.ttl,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
    this.placeholderBuilder,
    this.errorBuilder,
    this.svgBuilder,
    this.fadeInDuration = const Duration(milliseconds: 300),
    this.fadeInCurve = Curves.easeIn,
  }) : source = NetworkImageSource(url, headers: headers);

  CachedSvgImage.file(
    String path, {
    super.key,
    this.manager,
    this.ttl,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
    this.placeholderBuilder,
    this.errorBuilder,
    this.svgBuilder,
    this.fadeInDuration = const Duration(milliseconds: 300),
    this.fadeInCurve = Curves.easeIn,
  }) : source = FileImageSource(path);

  CachedSvgImage.memory(
    Uint8List bytes, {
    required String uniqueKey,
    super.key,
    this.manager,
    this.ttl,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
    this.placeholderBuilder,
    this.errorBuilder,
    this.svgBuilder,
    this.fadeInDuration = const Duration(milliseconds: 300),
    this.fadeInCurve = Curves.easeIn,
  }) : source = BytesImageSource(bytes, uniqueKey: uniqueKey);

  final ImageSource source;

  /// `null` = usa [AllImageCache.instance].
  final ImageCacheManager? manager;

  /// Optional positive-cache TTL for this SVG.
  ///
  /// `null` delegates to the manager policy. If the manager also has no TTL
  /// policy, the SVG does not expire by time.
  final Duration? ttl;

  final double? width;
  final double? height;
  final BoxFit fit;
  final AlignmentGeometry alignment;

  final CachedImagePlaceholderBuilder? placeholderBuilder;
  final CachedImageErrorBuilder? errorBuilder;
  final CachedSvgBuilder? svgBuilder;

  final Duration fadeInDuration;
  final Curve fadeInCurve;

  @override
  State<CachedSvgImage> createState() => _CachedSvgImageState();
}

class _CachedSvgImageState extends State<CachedSvgImage> {
  late Future<Uint8List> _future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant CachedSvgImage oldWidget) {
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
        key: const ValueKey('all_image_cache_svg_error'),
        child:
            widget.errorBuilder?.call(context, snapshot.error!) ??
            SizedBox(width: widget.width, height: widget.height),
      );
    }

    if (snapshot.connectionState == ConnectionState.done && snapshot.hasData) {
      final bytes = snapshot.data!;
      return KeyedSubtree(
        key: const ValueKey('all_image_cache_svg'),
        child:
            widget.svgBuilder?.call(context, bytes) ??
            SvgPicture.memory(
              bytes,
              width: widget.width,
              height: widget.height,
              fit: widget.fit,
              alignment: widget.alignment,
              placeholderBuilder: widget.placeholderBuilder,
              errorBuilder: widget.errorBuilder == null
                  ? null
                  : (context, error, stackTrace) {
                      return widget.errorBuilder!(context, error);
                    },
            ),
      );
    }

    return KeyedSubtree(
      key: const ValueKey('all_image_cache_svg_placeholder'),
      child:
          widget.placeholderBuilder?.call(context) ??
          SizedBox(width: widget.width, height: widget.height),
    );
  }
}
