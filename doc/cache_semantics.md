# Cache semantics

This document is the behavioral contract for the stable `all_image_cache`
engine. It describes concurrent asynchronous operations within one manager
instance. It does not claim cross-isolate or multi-process locking.

## Identity

A cache entry belongs to the complete `ImageSource` identity:

- network: URL plus header names/values;
- file: exact path string;
- bytes: caller-provided `uniqueKey`.

The default generator uses a versioned SHA-256 key. Different Authorization or
Cookie values must never share bytes. Custom key generators and fetchers are
trusted application code and are responsible for preserving source identity.

On IO platforms, metadata is separated by the `all_box` container and blobs
are stored in a versioned, SHA-256 container namespace. Clearing one container
must not delete another container's blobs.

## Lookup

```text
valid L1 -> return L1
L1 miss + valid L2 -> return L2 and populate L1
L1/L2 miss -> fetch, optionally compress, persist L2, populate L1
```

Expired entries are not normal hits. They are candidates for the stale policy
only when refresh fails.

## Simultaneous fetch

```text
get(A) + get(A) -> one fetch for the current generation
get(A) + get(B) -> independent work
```

Only the first request's progress callback observes a deduplicated fetch.
Callers must not use progress callbacks as completion signals.

## Authoritative operations

`putBytes`, `putSourceBytes`, `evict`, `evictSource`, `refresh`, and `clear`
change cache authority.

```text
old get(A) + evict(A)
-> the old caller may complete
-> old work cannot repopulate L1/L2
```

```text
old get(A/V1) + refresh(A/V2)
-> V2 owns the final persisted state
```

```text
old fetch V1 + putSourceBytes(V2)
-> V2 owns the final persisted state
```

Mutations are serialized per key. Generation checks prevent work that started
under an older authority from writing.

## Clear

`clear()` is a temporal barrier:

- work started before clear may complete for its original caller;
- pre-clear work cannot repopulate L1/L2 afterward;
- public work started while clear is running waits for clear;
- a post-clear `put` survives after both operations complete.

Clear affects the manager's byte caches and provider identities. It does not
globally clear unrelated entries from Flutter's `ImageCache`.

## Decode failure

Decode/parse failure conditionally removes only the bytes that failed:

```text
decode V1 fails + cache still contains V1 -> remove V1
decode V1 fails + cache contains V2 -> preserve V2
```

Widgets do not retry automatically. A later load may fetch corrected bytes.

## Stale fallback

The default policy allows stale bytes only for:

- `ImageNetworkTimeoutException`;
- `ImageNetworkException`;
- HTTP 5xx.

The default rejects stale fallback for:

- 401/403;
- 404 and other 4xx;
- compression errors;
- storage errors;
- download-limit errors;
- arbitrary/programming errors.

Applications can inject `StaleFallbackPolicy` to make a different explicit
choice. A `hitStale` event contains only the error type as its reason.

## Negative cache

Negative cache is opt-in through `negativeCacheDuration`. Only configured HTTP
status codes are stored. Put, evict, refresh, and clear invalidate relevant
negative records. A failure from an old generation cannot install a negative
record over newer authoritative bytes.

## Byte ownership

A successful insertion snapshots the buffer owned by the cache. Reads return
unmodifiable views. Consumers cannot mutate persisted cache content through a
returned `Uint8List`.

`BytesImageSource` itself still references the buffer supplied to its
constructor; callers must not mutate that source buffer while it may be
fetched.

## Persistent commit

Blob writes use:

```text
unique tmp -> write + flush -> create + flush transaction marker
-> preserve previous target as backup -> rename tmp to target
-> persist metadata -> remove transaction marker (commit point)
-> remove backup
```

If metadata persistence fails during overwrite, the previous blob is restored.
If the process terminates before the transaction marker is removed, startup
recovery invalidates the target and all transaction artifacts. This is an
intentional cold-miss policy: recovery never combines bytes from an ambiguous
generation with either old or new metadata, even when both blobs have the same
size. Metadata left behind is removed by the normal missing-blob self-heal.

Orphan temporary files are removed. A markerless backup from the legacy layout
is restored when its target is missing.

Metadata records have an explicit schema version. Unknown or malformed records,
missing blobs, and size mismatches are removed and treated as cold misses.

`all_box 1.0.0` stores metadata through `writeAndSave`. LRU touch timestamps
remain optimistic/debounced; their asynchronous persistence failures are
reported as `CacheEventType.persistenceError`.

## Lifecycle

`ImageCacheManager.dispose()`:

- is idempotent;
- prevents new public work;
- invalidates authority of older work;
- waits for active key mutations;
- releases resources explicitly owned by the manager;
- does not delete persistent cache entries.

`AllImageCache.init()` disposes its previous manager before reinitializing.
`AllImageCache.dispose()` closes the native HTTP client and `all_box` container.

One manager/cache owner per application isolate is the supported model.
