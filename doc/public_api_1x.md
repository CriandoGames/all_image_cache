# Public API stability for 1.x

This document defines the compatibility boundary planned for
`all_image_cache 1.0.0`.

The 1.x SDK baseline is Dart 3.3.0 and Flutter 3.19.0. See
[minimum supported versions](minimum_versions.md) for derivation and CI
coverage.

Only symbols exported by `package:all_image_cache/all_image_cache.dart` are
public. Direct imports from `lib/src/` and members annotated `@internal` or
`@visibleForTesting` are not part of the compatibility contract.

## Compatibility policy

During the complete 1.x line:

- stable symbols will not be removed or renamed;
- required parameters will not be added to existing call sites;
- existing parameter and return types will not be narrowed;
- documented lifecycle, cache identity, stale, and persistence semantics will
  remain compatible;
- deprecated compatibility aliases documented below will remain callable;
- new optional APIs may be added;
- bug, security, privacy, and data-corruption fixes may reject behavior that
  was never part of the documented contract.

Exception messages, `toString()` formatting, diagnostic event payload maps,
and implementation types are not compatibility surfaces.

## Stable application API

The following application-facing APIs are stable for 1.x:

- `AllImageCache.instance`, `isInitialized`, `init()`, and `dispose()`;
- every documented `AllImageCache.init()` option, including
  `validateContainerName` and `staleFallbackPolicy`;
- `CachedImage`, `CachedSvgImage`, `CachedImageProvider`, and their public
  builders and constructors;
- `ImageSource`, `NetworkImageSource`, `FileImageSource`, and
  `BytesImageSource`;
- `ImageCacheManager.getBytes()`, `precache()`, `putSourceBytes()`,
  `evictSource()`, `refresh()`, `clear()`, `l2Stats()`, and `dispose()`;
- `StaleFallbackPolicy` and `defaultStaleFallbackPolicy`.

`validateContainerName` remains a compatibility escape hatch throughout 1.x.
Its default is `true`. Setting it to `false` disables strict portable-name
validation, but does not guarantee that every name is accepted by the
filesystem or metadata backend.

Both disposal APIs are idempotent and do not clear persistent cache entries.
Operations started before manager disposal may complete for their original
caller but lose authority to persist. New manager operations throw
`StateError`.

The `StaleFallbackPolicy` callback signature is frozen for 1.x. The default
policy permits stale bytes only for transport failures, configured network
timeouts, and HTTP 5xx responses.

## Stable advanced API

The public contracts and built-in implementations exported by the package
remain supported extension points:

- `ImageCacheStore`, `ImageFetcher`, `ImageCompressor`, `CleanupStrategy`,
  `CacheKeyGenerator`, `ImageCacheLogger`, and `CacheTtlResolver`;
- their associated public value types and callback typedefs;
- `TtlCleanupStrategy`, `LruCleanupStrategy`, `NoCleanupStrategy`;
- `Sha256CacheKeyGenerator`, `AllValidationsKeyGenerator`, and
  `ValidationKeyGenerator`;
- `NoopImageCompressor` and `NoopCacheLogger`;
- `CacheEntryMeta`, `CacheStoreStats`, `CacheEvent`, and `CacheEventType`.

The `ImageCacheManager` constructor and its dependency-injection parameters
are also part of the advanced 1.x API. Callers own injected dependencies unless
they explicitly provide an `onDispose` callback that releases them.

Existing enum values and event meanings will not be removed or repurposed.
`CacheEventType` will not gain new values during 1.x; new diagnostic event
kinds require the next major version.

## Raw-key operations

`ImageCacheManager.putBytes(String key, ...)` and `evict(String key)` remain
stable advanced escape hatches for 1.x.

Their `key` is an opaque logical cache key. To make an entry reachable through
`getBytes(source)`, it must equal the value produced by the manager's configured
`CacheKeyGenerator` for that source. The package does not translate arbitrary
keys back into source identities.

Applications should normally use `putSourceBytes()` and `evictSource()`.
Raw-key APIs are intended for engine integrations, migrations, diagnostics,
and callers that deliberately own the key schema.

## Statistics

`ImageCacheManager.l2Stats()` is the canonical statistics API. It reports only
L2:

- the persistent disk-backed layer on native platforms;
- the process-local secondary layer on Web.

It does not include L1 memory entries or Flutter's decoded `ImageCache`.

The old `stats()` method is deprecated because its name did not expose that
scope. It remains an exact alias of `l2Stats()` throughout 1.x and may be
removed only in 2.0.0.

`ImageCacheStore.stats()` continues to describe the specific store instance on
which it is invoked.

## Exceptions

The following package-owned exception types and their public fields are stable
for 1.x:

| Exception | Contract |
| --- | --- |
| `ImageHttpException` | A built-in network request received a non-2xx status; `statusCode` and redacted origin `uri` are available |
| `ImageDownloadTooLargeException` | The configured response limit was exceeded; `maxBytes` and `receivedBytes` are available |
| `ImageNetworkTimeoutException` | The configured request or stream timeout elapsed; `timeout` is available |
| `ImageNetworkException` | The HTTP transport failed before a valid response completed; `cause` may contain the original error |
| `StateError` | Invalid cache lifecycle, missing initialization, concurrent initialization, disposed manager, or no matching fetcher |

The exact message and `toString()` text are diagnostic and not stable.
`ImageNetworkException.toString()` will continue to avoid rendering its cause.

Errors thrown by injected fetchers, stores, compressors, cleanup strategies,
loggers, `all_box`, or platform file APIs propagate unless a documented policy
handles them. Their types are owned by those dependencies and are not
normalized into package exceptions.

Invalid arguments are programmer errors and may produce `ArgumentError` or
`FormatException`. The exact distinction and message are not frozen; callers
must provide inputs that satisfy the documented preconditions.

## Internal and testing-only members

These operations are intentionally outside the 1.x compatibility contract:

- `ImageCacheManager.obtainProviderCacheToken()`;
- `ImageCacheManager.evictSourceIfCurrent()`;
- `AllImageCache.debugOverride()` and `debugReset()`;
- every symbol reachable only through a direct `src/` import.

The first two coordinate Flutter provider identity and decode-failure recovery.
They live on an `@internal` extension that the package barrel does not export,
instead of being public members of `ImageCacheManager`.
`debugOverride()` and `debugReset()` are testing hooks; production lifecycle
must use `init()` and `dispose()`.
