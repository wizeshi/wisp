# wisp Handoff Cartridges

Handoff cartridges integrate cloud or external remote-playback ecosystems (such as Spotify Connect) into wisp's unified Handoff device picker (`ConnectMenu`), `ConnectSessionProvider`, and playback transport layer—keeping wisp's built-in LAN Handoff protocol separate and intact.

---

## Manifest Fields (`manifest.json`)

```json
{
  "id": "spotify",
  "name": "Spotify Connect",
  "version": "1.0.0",
  "type": "handoff",
  "entry": "index.js",
  "author": "wisp",
  "description": "Two-way Spotify Connect device discovery, transfer, and remote playback control.",
  "service": "spotify",
  "dependencies": ["auth/spotify"],
  "permissions": ["network", "websocket"],
  "capabilities": ["two_way_control", "transfer", "remote_volume", "device_discovery"],
  "supportedSources": ["spotify"],
  "files": ["manifest.json", "index.js", "icon.svg"]
}
```

- `type`: must be `"handoff"`.
- `permissions`: must include `"websocket"` if using `wisp.ws.*`.
- `capabilities`: subset of `["two_way_control", "transfer", "remote_volume", "device_discovery"]`.

---

## Exported Functions (`index.js`)

| Export | Required | Description |
| --- | --- | --- |
| `start()` | Yes | Connects to the remote cluster and registers this device. Returns `{ ok, status?, error? }`. |
| `stop()` | Yes | Deregisters the device and closes sockets/timers cleanly. |
| `transferTo(deviceId, opts)` | Yes | Transfers active playback to `deviceId` (`opts: { play?: boolean }`). |
| `sendCommand(cmd)` | Yes | Sends `{ action, payload, targetDeviceId? }` to the active or targeted device. |
| `refresh()` | Optional | Refreshes cluster state and device list on demand. |
| `publishLocalState(state)` | Optional | Publishes wisp's local playback state while wisp is the active device. |
| `setVolume(deviceId, volume01)` | Optional | Sets remote device volume (`0.0..1.0`). |
| `isConfigured()` | Optional | Returns `boolean`. Defaults to `true` if omitted. |

---

## Outbound Events (`wisp.handoff.emit(event)`)

- `{ type: "status", data: { state, localDeviceId?, connectionId?, message? } }`
  where `state` is `"disconnected" | "connecting" | "connected" | "reconnecting" | "error"`.
- `{ type: "cluster", data: { activeDeviceId?, localDeviceId?, devices: [...], remotePlayer?: {...}, updatedAtMs } }`.
- `{ type: "command", data: { action, payload, senderDeviceId?, messageIdent? } }`
  where `action` is `"play" | "pause" | "resume" | "seek" | "skip_next" | "skip_prev" | "set_shuffle" | "set_repeat" | "set_volume" | "add_to_queue" | "play_next" | "transfer"`.
- `{ type: "yield", reason: "..." }` when another device takes over playback and wisp should pause local audio.
