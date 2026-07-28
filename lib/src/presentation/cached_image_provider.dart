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
  }) : _cacheToken = null;

  const CachedImageProvider._(
    this.source, {
    required this.manager,
    required this.ttl,
    required this.scale,
    required Object cacheToken,
  }) : _cacheToken = cacheToken;

  final ImageSource source;
  final ImageCacheManager? manager;
  final Duration? ttl;
  final double scale;
  final Object? _cacheToken;

  @override
  Future<CachedImageProvider> obtainKey(ImageConfiguration configuration) {
    final effectiveManager = manager ?? AllImageCache.instance;
    final token = effectiveManager.obtainProviderCacheToken(source, ttl: ttl);
    if (identical(token, _cacheToken)) {
      return SynchronousFuture<CachedImageProvider>(this);
    }
    return SynchronousFuture<CachedImageProvider>(
      CachedImageProvider._(
        source,
        manager: manager,
        ttl: ttl,
        scale: scale,
        cacheToken: token,
      ),
    );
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
      try {
        await effectiveManager.evictSourceIfCurrent(
          key.source,
          failedBytes: bytes,
        );
      } catch (_) {
        // Preserve the original decode error.
      }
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
      identical(other._cacheToken, _cacheToken) &&
      identical(other.manager, manager);

  @override
  int get hashCode => Object.hash(
        source,
        ttl,
        scale,
        _cacheToken == null ? null : identityHashCode(_cacheToken),
        manager == null ? null : identityHashCode(manager),
      );

  @override
  String toString() =>
      'CachedImageProvider(${source.runtimeType}, ttl: $ttl, scale: $scale)';
}
