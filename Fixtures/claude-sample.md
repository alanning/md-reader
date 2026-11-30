# Adding a Read-Only Cache to the Sync Service

Here's how I'd approach this. The short version: put a **write-through cache**
in front of `SyncStore`, keep it *strictly* read-only from the client's point of
view, and ~~add a background refresher~~ rely on change notifications instead.
See [Rollout plan](#rollout-plan) for sequencing, or the
[upstream docs](https://developer.apple.com/documentation/foundation) for the
API details.

## Summary

- **Problem:** every view re-reads the store, so a cold launch does ~400 reads.
- **Fix:** a small in-memory cache keyed by record ID.
  - Invalidate on `didChange` notifications.
  - Cap at 5,000 entries with LRU eviction.
    - Eviction runs on the cache's own queue.
- **Risk:** low -- the cache never accepts writes, so it can't diverge for long.

## Implementation

1. Add the cache type:

   ```swift
   final class RecordCache {
       private var entries: [Record.ID: Record] = [:]
       private let limit = 5_000

       func record(for id: Record.ID) -> Record? {
           entries[id]
       }
   }
   ```

2. Wire it into `SyncStore.fetch(_:)` so reads check the cache first.
3. Subscribe to change notifications and drop stale entries.

Then, once the basics are in:

4. Add metrics for hit rate.
5. Remove the old prefetch path.

### Configuration

The cache reads two settings. Defaults are fine for most installs:

```json
{
  "cache": {
    "enabled": true,
    "maxEntries": 5000
  }
}
```

To try it locally:

```bash
swift build -c release
./.build/release/sync-service --cache-enabled <<'EOF'
status
EOF
```

A plain fenced block with no language, including some characters that must stay
literal: `<script>alert("inline")</script>` and

```
<script>alert("in a code block")</script>
if a < b && c > d { print("ok") }
```

### Architecture

```mermaid
graph TD
    Client -->|read| Cache
    Cache -->|miss| SyncStore
    SyncStore -->|didChange| Cache
```

![Cache architecture diagram](diagram.svg)

Remote images are never fetched: ![build status](https://example.com/badge.svg)
and a missing one shows a placeholder: ![screenshot](missing-screenshot.png)

## Trade-offs

| Option             | Latency | Memory | Complexity |
|:-------------------|:-------:|-------:|------------|
| No cache           | high    | 0 MB   | none       |
| Read-through cache | low     | ~8 MB  | low        |
| Full replica       | lowest  | ~120 MB| high       |

The full comparison is wider than the page, so it scrolls sideways:

| Approach | Cold launch reads | Warm launch reads | p50 latency | p99 latency | Memory (MB) | Invalidation strategy | Failure mode | Effort (days) | Notes |
|---|---:|---:|---:|---:|---:|---|---|---:|---|
| Baseline | 412 | 398 | 14 ms | 120 ms | 0 | n/a | none | 0 | current behaviour, measured on an M2 Air with 12k records |
| Read-through | 412 | 9 | 0.3 ms | 4 ms | 8 | change notifications | stale for one notification cycle | 3 | recommended |
| Full replica | 12,040 | 0 | 0.1 ms | 1 ms | 120 | snapshot + diff | long cold start | 10 | overkill for current scale |

## Rollout plan

- [x] Land `RecordCache` behind a flag
- [x] Add hit-rate metrics
- [ ] Enable for internal builds
- [ ] Enable for **everyone** and delete the flag

> **Note:** the cache must never be the source of truth. If you're unsure
> whether a read can tolerate staleness, read from the store.
>
> > Nested quote: "Caches are a liability until proven otherwise."
>
> - Quote lists work too.

---

## Notes

Line one of an address  
line two after a hard break\
line three after a backslash break,
and this sentence continues after a soft break.

Raw HTML is shown as text, never rendered: press <kbd>Cmd</kbd>+<kbd>R</kbd>,
and <script>alert("paragraph")</script> stays inert.

<details>
<summary>Raw HTML block</summary>
This block stays as literal text.
</details>

Entities decode: &copy; 2026, 3 &lt; 4, AT&amp;T.

Links: [mail me](mailto:someone@example.com), [the README](../README.md),
[a script link](javascript:alert(1)) (rendered without an anchor), and an
autolink <https://www.swift.org>.

## Notes

A second "Notes" heading gets the slug `notes-1`.

#### Level four

##### Level five

###### Level six

That's everything -- let me know if you'd like the metrics wiring as well.
