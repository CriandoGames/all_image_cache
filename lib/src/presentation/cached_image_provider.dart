import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../config/all_image_cache.dart';
import '../domain/domain.dart';
import '../engine/image_cache_manager.dart';

/// [ImageProvider] backed by [ImageCacheManager].
///
/// Use it when an API requires an [ImageProvider], such as `DecorationImage`.
/// This is for raster images; SVG should use [CachedSvgImage].
///
/// PT-BR: [ImageProvider] sobre a engine desta lib — use quando precisar de um
/// `ImageProvider` de verdade (ex: `DecorationImage`, `Image(image: ...)`)
/// em vez do widget [CachedImage] pronto.
///
/// An [ImageProvider] only supplies decoded frames. It cannot own placeholder,
/// fade, or crossfade UI. Use [CachedImage.imageBuilder] when an animated
/// `Container`, `ClipRRect`, `CircleAvatar`, or similar composition is needed.
///
/// Se [manager] não for informado, usa [AllImageCache.instance] (é
/// preciso ter chamado `AllImageCache.init()` antes).
class CachedImageProvider extends ImageProvider<CachedImageProvider> {
  const CachedImageProvider(
    this.source, {
    this.manager,
    this.ttl,
    this.scale = 1.0,
  });

  final ImageSource source;
  final ImageCacheManager? manager;
  final Duration? ttl;
  final double scale;

  @override
  Future<CachedImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<CachedImageProvider>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    CachedImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: key.scale,
      debugLabel: key.source.toString(),
    );
  }

  Future<ui.Codec> _loadAsync(
    CachedImageProvider key,
    ImageDecoderCallback decode,
  ) async {
    final effectiveManager = key.manager ?? AllImageCache.instance;
    final Uint8List bytes;
    try {
      bytes = await effectiveManager.getBytes(key.source, ttl: key.ttl);
    } catch (error, stackTrace) {
      scheduleMicrotask(() {
        PaintingBinding.instance.imageCache.evict(key);
      });
      Error.throwWithStackTrace(error, stackTrace);
    }
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      return await decode(buffer);
    } catch (error, stackTrace) {
      scheduleMicrotask(() {
        PaintingBinding.instance.imageCache.evict(key);
      });
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  @override
  bool operator ==(Object other) =>
      other is CachedImageProvider &&
      other.source == source &&
      other.ttl == ttl &&
      other.scale == scale &&
      identical(other.manager, manager);

  @override
  int get hashCode => Object.hash(
    source,
    ttl,
    scale,
    manager == null ? null : identityHashCode(manager),
  );

  @override
  String toString() =>
      'CachedImageProvider(${source.runtimeType}, ttl: $ttl, scale: $scale)';
}
