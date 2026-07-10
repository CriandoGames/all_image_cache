import '../models/image_source.dart';

/// Resolves an optional positive-cache TTL for an image source.
///
/// Returning `null` means the entry should not expire by time unless another
/// TTL policy applies.
typedef CacheTtlResolver = Duration? Function(ImageSource source);
