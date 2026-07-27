# Cache consistency and invalidation

`all_image_cache` coordinates three cache levels:

| Level | Content | TTL owner | Invalidation |
|---|---|---|---|
| L1 | compressed bytes in memory | `ImageCacheManager` | `evictSource`, `refresh`, `clear` |
| L2 | compressed bytes in persistent storage | `ImageCacheManager` | `evictSource`, `refresh`, `clear` |
| Flutter `ImageCache` | decoded raster frames | provider identity token | a new token after TTL/invalidation |

`CachedImageProvider` does not clear Flutter's global cache. Its obtained key
contains a private token supplied by its manager. The token remains stable
while the cached content is valid, preserving fast decoded-frame hits. It
changes when the effective TTL expires, a source is evicted/refreshed, or the
manager is cleared. A subsequent provider resolution therefore cannot reuse a
decoded frame that belongs to invalid bytes in L1/L2.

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
