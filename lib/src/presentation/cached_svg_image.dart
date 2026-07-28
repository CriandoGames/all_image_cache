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
/// validates the vector before mounting it and should be preferred when a fade
/// tied to successful SVG parsing is required.
///
/// PT-BR: Builder alternativo para quem quer controlar a renderizacao SVG depois
/// que os bytes ja foram obtidos pelo cache.
typedef CachedSvgBuilder = Widget Function(
    BuildContext context, Uint8List bytes);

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
  late Future<_ReadySvg> _future;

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
        oldWidget.ttl != widget.ttl ||
        oldWidget.svgBuilder != widget.svgBuilder) {
      _load();
    }
  }

  void _load() {
    final manager = widget.manager ?? AllImageCache.instance;
    _future = _loadAndValidateSvg(
      manager,
      widget.source,
      ttl: widget.ttl,
      validate: widget.svgBuilder == null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_ReadySvg>(future: _future, builder: _childFor);
  }

  Widget _childFor(BuildContext context, AsyncSnapshot<_ReadySvg> snapshot) {
    if (snapshot.hasError) {
      return _error(context, snapshot.error!);
    }

    if (snapshot.connectionState == ConnectionState.done && snapshot.hasData) {
      final readySvg = snapshot.data!;
      final customBuilder = widget.svgBuilder;
      if (customBuilder != null) {
        final customSvg = KeyedSubtree(
          key: ValueKey<(String, ImageSource)>(('svg', widget.source)),
          child: customBuilder(context, readySvg.bytes),
        );
        return _crossFadeFromPlaceholder(context, customSvg);
      }

      final svg = KeyedSubtree(
        key: ValueKey<(String, ImageSource)>(('svg', widget.source)),
        child: SvgPicture(
          readySvg.loader!,
          width: widget.width,
          height: widget.height,
          fit: widget.fit,
          alignment: widget.alignment,
          placeholderBuilder: (_) => _placeholder(context),
        ),
      );
      return _crossFadeFromPlaceholder(context, svg);
    }

    return _placeholder(context);
  }

  Widget _placeholder(BuildContext context) {
    return KeyedSubtree(
      key: ValueKey<(String, ImageSource)>(('svg-placeholder', widget.source)),
      child: widget.placeholderBuilder?.call(context) ??
          SizedBox(width: widget.width, height: widget.height),
    );
  }

  Widget _error(BuildContext context, Object error) {
    return KeyedSubtree(
      key: ValueKey<(String, ImageSource)>(('svg-error', widget.source)),
      child: widget.errorBuilder?.call(context, error) ??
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

final class _ReadySvg {
  const _ReadySvg(this.bytes, this.loader);

  final Uint8List bytes;
  final SvgBytesLoader? loader;
}

Future<_ReadySvg> _loadAndValidateSvg(
  ImageCacheManager manager,
  ImageSource source, {
  Duration? ttl,
  required bool validate,
}) async {
  final bytes = await manager.getBytes(source, ttl: ttl);
  if (!validate) return _ReadySvg(bytes, null);

  final loader = SvgBytesLoader(bytes);

  try {
    final pictureInfo = await vg.loadPicture(loader, null);
    pictureInfo.picture.dispose();
  } catch (_) {
    try {
      await manager.evictSourceIfCurrent(source, failedBytes: bytes);
    } catch (_) {
      // Preserve the original SVG parse error shown by the widget.
    }
    rethrow;
  }

  return _ReadySvg(bytes, loader);
}
