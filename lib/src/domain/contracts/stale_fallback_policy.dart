import '../models/image_source.dart';
import 'image_fetcher.dart';

/// Decides whether expired bytes may be returned after [error].
///
/// The policy is evaluated only when an expired L1/L2 entry exists. Returning
/// `false` preserves the original error.
///
/// This callback signature is stable for the complete 1.x line.
typedef StaleFallbackPolicy = bool Function(ImageSource source, Object error);

/// Conservative stale fallback used by default.
///
/// Stale bytes are allowed for explicit network timeouts, transport failures,
/// and HTTP 5xx responses. Authentication/authorization failures, missing
/// resources, compression errors, storage failures, and programming errors do
/// not use stale bytes by default.
bool defaultStaleFallbackPolicy(ImageSource source, Object error) {
  if (error is ImageNetworkTimeoutException || error is ImageNetworkException) {
    return true;
  }
  return error is ImageHttpException &&
      error.statusCode >= 500 &&
      error.statusCode < 600;
}
