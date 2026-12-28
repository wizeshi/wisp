# wisp Scrobbling Cartridges

Scrobbling cartridges receive playback events from wisp's host `ScrobbleTrackerService` to sync listening history, stream stats, and now-playing presence to external services (such as Spotify, ListenBrainz, or Last.fm).

Unlike `metadata`, `audio`, and `lyrics` cartridges (which pick one winner by priority), scrobbling uses a **fan-out model**: every enabled and configured scrobbling cartridge receives matching playback events concurrently and independently.

---

## Manifest Fields (`manifest.json`)

```json
{
  "id": "spotify",
  "name": "Spotify",
  "version": "1.0.0",
  "type": "scrobbling",
  "entry": "index.js",
  "author": "wisp",
  "description": "Reports listening history, stream stats, and presence to Spotify.",
  "service": "spotify",
  "dependencies": ["auth/spotify"],
  "capabilities": ["scrobble", "presence", "play_history"],
  "supportedSources": ["spotify"],
  "permissions": ["network"],
  "files": ["manifest.json", "index.js", "icon.svg"]
}
```

- `type`: must be `"scrobbling"`.
- `capabilities`: subset of `["scrobble", "now_playing", "presence", "play_history"]`.
- `supportedSources` *(optional)*: lowercase source IDs accepted by this cartridge (e.g. `["spotify"]`). Omit or include `"*"` to accept all music sources.

---

## Exported Functions (`index.js`)

| Export | Required | Description |
| --- | --- | --- |
| `scrobble(payload)` | Yes | Submits a completed play. Returns `{ ok, retryable?, status?, error? }`. |
| `updateNowPlaying(payload)` | Optional | Called once per track after ~2.5s of playback when `"now_playing"` or `"presence"` capability is declared. |
| `isConfigured()` | Optional | Returns `boolean`. When `false`, the host skips dispatching without recording errors. Defaults to `true` if omitted. |

---

## Payloads

### `NowPlayingPayload`
```json
{
  "trackId": "3FZoov0ORtnr8TznSNI1y2",
  "source": "spotify",
  "uri": "spotify:track:3FZoov0ORtnr8TznSNI1y2",
  "title": "Song Title",
  "artists": [{ "id": "artist_id", "name": "Artist Name" }],
  "album": { "id": "album_id", "name": "Album Name" },
  "durationMs": 198840,
  "startedAtMs": 1797933664049,
  "contextUri": "spotify:playlist:37i9dQZF1DXcBWIGoYBM5M",
  "contextIndex": 0,
  "shuffle": false
}
```

### `ScrobblePayload`
Extends `NowPlayingPayload` with:
- `listenedMs`: active playing duration in milliseconds (excludes pauses; unaffected by seeks).
- `endedAtMs`: epoch timestamp in milliseconds when the play session finalized.
- `reason`: `"track_done" | "skipped" | "stopped" | "shutdown"`.

---

## Error & Retry Semantics

- Return `{ ok: true }` on success.
- Return `{ ok: false, retryable: true, status, error }` for transient failures (network errors, HTTP `429`, HTTP `5xx`) so the host queues the play in `scrobble_queue.json` with exponential backoff (up to 14 days / 500 items per cartridge).
- Return `{ ok: false, retryable: false, status, error }` for permanent failures (HTTP `400`, unauthenticated after refresh, unsupported track URI).
