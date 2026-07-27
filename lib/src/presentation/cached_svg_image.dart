import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../config/all_image_cache.dart';
import '../domain/domain.dart';
import '../engine/image_cache_manager.dart';
import 'cached_image.dart';
import 'ready_image_cross_fade.dart';

/// Builds a custom widget from cached SVG bytes.
///
/// A custom builder owns its rendering pipeline, so the package cannot observe
/// when that custom content becomes paint-ready. The default `SvgPicture` path
/// uses `flutter_svg`'s readiness callback and should be preferred when a fade
/// tied to successful SVG parsing is required.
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
    this.fadeOutDuration,
    this.fadeInCurve = Curves.easeIn,
    this.fadeOutCurve = Curves.linear,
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
    this.fadeOutDuration,
    this.fadeInCurve = Curves.easeIn,
    this.fadeOutCurve = Curves.linear,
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
    this.fadeOutDuration,
    this.fadeInCurve = Curves.easeIn,
    this.fadeOutCurve = Curves.linear,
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
    this.fadeOutDuration,
    this.fadeInCurve = Curves.easeIn,
    this.fadeOutCurve = Curves.linear,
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
  final Duration? fadeOutDuration;
  final Curve fadeInCurve;
  final Curve fadeOutCurve;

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
    return FutureBuilder<Uint8List>(future: _future, builder: _childFor);
  }

  Widget _childFor(BuildContext context, AsyncSnapshot<Uint8List> snapshot) {
    if (snapshot.hasError) {
      return _error(context, snapshot.error!);
    }

    if (snapshot.connectionState == ConnectionState.done && snapshot.hasData) {
      final bytes = snapshot.data!;
      final customBuilder = widget.svgBuilder;
      if (customBuilder != null) {
        final customSvg = KeyedSubtree(
          key: ValueKey<(String, ImageSource)>(('svg', widget.source)),
          child: customBuilder(context, bytes),
        );
        return _crossFadeFromPlaceholder(context, customSvg);
      }

      return SvgPicture.memory(
        bytes,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        alignment: widget.alignment,
        placeholderBuilder: (_) => _placeholder(context),
        imageBuilder: (context, child) {
          final svg = KeyedSubtree(
            key: ValueKey<(String, ImageSource)>(('svg', widget.source)),
            child: child,
          );
          return _crossFadeFromPlaceholder(context, svg);
        },
        errorBuilder: (context, error, stackTrace) {
          final manager = widget.manager ?? AllImageCache.instance;
          unawaited(
            _evictAfterSvgDecodeFailure(manager, widget.source, snapshot.data!),
          );
          return _error(context, error);
        },
      );
    }

    return _placeholder(context);
  }

  Widget _placeholder(BuildContext context) {
    return KeyedSubtree(
      key: ValueKey<(String, ImageSource)>(('svg-placeholder', widget.source)),
      child:
          widget.placeholderBuilder?.call(context) ??
          SizedBox(width: widget.width, height: widget.height),
    );
  }

  Widget _error(BuildContext context, Object error) {
    return KeyedSubtree(
      key: ValueKey<(String, ImageSource)>(('svg-error', widget.source)),
      child:
          widget.errorBuilder?.call(context, error) ??
          SizedBox(width: widget.width, height: widget.height),
    );
  }

  Widget _crossFadeFromPlaceholder(BuildContext context, Widget svg) {
    final fadeOutDuration = widget.fadeOutDuration ?? widget.fadeInDuration;
    if (widget.fadeInDuration == Duration.zero &&
        fadeOutDuration == Duration.zero) {
      return svg;
    }

    return ReadyImageCrossFade(
      key: ValueKey<(String, ImageSource)>(('svg-crossfade', widget.source)),
      image: svg,
      placeholder: _placeholder(context),
      fadeInDuration: widget.fadeInDuration,
      fadeOutDuration: fadeOutDuration,
      fadeInCurve: widget.fadeInCurve,
      fadeOutCurve: widget.fadeOutCurve,
    );
  }
}

Future<void> _evictAfterSvgDecodeFailure(
  ImageCacheManager manager,
  ImageSource source,
  Uint8List failedBytes,
) async {
  try {
    await manager.evictSourceIfCurrent(source, failedBytes: failedBytes);
  } catch (_) {
    // Preserve the original SVG parse/render error shown by the widget.
  }
}
