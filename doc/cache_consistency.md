# Cache consistency and invalidation

`all_image_cache` coordinates three cache levels:

| Level | Content | TTL owner | Invalidation |
|---|---|---|---|
| L1 | compressed bytes in memory | `ImageCacheManager` | `putBytes`, `putSourceBytes`, `evictSource`, `refresh`, `clear` |
| L2 | compressed bytes in persistent storage | `ImageCacheManager` | `putBytes`, `putSourceBytes`, `evictSource`, `refresh`, `clear` |
| Flutter `ImageCache` | decoded raster frames | provider identity token | a new token after TTL, authoritative write, or invalidation |

`CachedImageProvider` does not clear Flutter's global cache. Its obtained key
contains a private token supplied by its manager. The token remains stable
while the cached content is valid, preserving fast decoded-frame hits. It
changes when the effective TTL expires, a source is evicted/refreshed, or the
manager is cleared. An authoritative write also changes it. A subsequent
provider resolution therefore cannot reuse a decoded frame that belongs to
invalid bytes in L1/L2.

Provider-token records use an LRU capped at 1,000 entries. Removing a record is
safe: tokens use object identity, so a newly created record cannot collide with
an older Flutter cache key. No timer or listener is created per image.

## Concurrency policy

The most recent invalidation wins over work that started before it:

- `get(A) + get(A)` shares one in-flight fetch.
- `get(A) + evict(A)` lets the original caller receive its bytes, but those
  bytes cannot repopulate either store.
- `get(A) + refresh(A)` starts a new generation; the old result cannot
  overwrite the refreshed entry.
- `get(A) + putBytes(A)` lets the original caller finish, but the fetched
  result cannot overwrite or repopulate either store after the explicit write.
- negative-cache state followed by `putBytes(A)` is invalidated; the explicit
  bytes are immediately eligible for reads.
- a Flutter frame for bytes A followed by `putSourceBytes(B)` receives a new
  provider token, so the next provider resolution cannot reuse frame A.
- `putBytes(A) + refresh(A)` follows the same generation ordering: the most
  recently started authoritative mutation wins.
- a decode failure for bytes A followed by `putSourceBytes(B)` or
  `refresh(B)` conditionally compares the failed content with L1/L2, so it
  cannot evict B.
- `get(A) + clear()` lets the original caller finish, but leaves L1/L2 empty.
- concurrent refreshes coalesce after their invalidations when they reach the
  same current generation.

Downloads for different keys remain parallel. Mutations are serialized only
for the same cache key, closing the window where an older disk write could
finish after a newer refresh. Per-key mutation futures are removed immediately
after completion. Per-key generations are removed when no operation for that
key remains; a manager-wide generation handles `clear()`.

`clear()` affects only this manager's L1/L2 data and provider identity records.
It never calls `PaintingBinding.instance.imageCache.clear()`, so decoded images
owned by unrelated providers are not disturbed.

Invalidation affects subsequent provider resolution/rebuild. It does not force
an already-rendered widget to rebuild by itself.

## Byte ownership

A successful insertion makes one defensive copy and the cache owns that
buffer. Reads return unmodifiable views of the owned bytes. Callers therefore
cannot mutate cached content, while cache hits avoid copying an entire image.

## Decode failure recovery

Raster and SVG widgets pass the exact failed bytes to a conditional eviction
serialized with mutations for that source. The manager removes the entry only
when every present L1/L2 copy still matches those failed bytes. A newer
`putSourceBytes` or `refresh` therefore removes the stale failure's authority,
while current corrupted content is still evicted. The comparison runs only on
decode failure and adds no persistent records, timers, or listeners.

The widgets do not clear Flutter's global `ImageCache` and do not automatically
retry. A later rebuild can fetch corrected bytes without creating a request
loop.

## Persistent consistency

The default file store maps every logical cache key to a SHA-256 `.blob`
filename. This prevents arbitrary keys from creating nested paths or escaping
the configured blob directory. Public keys remain unchanged. Files written by
older versions with raw logical names are cold misses and are eventually
removed by the cache lifecycle.

If metadata persistence fails after a new blob is written, the new blob is
rolled back. If stored metadata reports a byte length different from the blob,
the inconsistent entry is removed and treated as a miss.

Blob writes use a unique temporary file, flush it, preserve an existing target
as a recovery backup, and rename the temporary file into place before metadata
is committed. Before target mutation, a flushed transaction marker is created.
The marker is removed only after durable metadata persistence and therefore
acts as the blob commit point. The backup remains available until that commit
succeeds. A metadata failure restores the previous blob.

On startup, a remaining transaction marker makes the blob generation
ambiguous. Recovery deletes the target and its transaction artifacts, forcing
a cold miss and metadata self-heal. It never accepts a same-size new blob with
old metadata. Markerless backups from the legacy layout are restored only when
their target is missing.

Each `all_box` container receives an independent, versioned blob directory.
Container clear/delete therefore cannot remove another container's files.

Malformed or unknown metadata schemas, missing blobs, and size mismatches are
removed and treated as cold misses.
