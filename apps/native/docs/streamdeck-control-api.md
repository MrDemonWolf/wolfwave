# Stream Deck Control API

> Living reference. This is the current wire contract for protocol v3, not a plan.
> It is enforced by `apps/streamdeck/tests/protocol.test.ts` and the `streamdeck` CI job.

The WebSocket transport accepts role-authenticated command frames and pushes two
state broadcasts, so a same-Mac Stream Deck can control WolfWave and reflect live
state on physical keys. Originally shipped as WW-36.

This doc is the app side only. The plugin that consumes it lives in
[`apps/streamdeck/`](../../streamdeck/README.md) (WW-45); its
`src/wolfwave/protocol.ts` is the TypeScript mirror of this contract, so a change
here needs the matching change there, and `PROTOCOL_VERSION` must equal
`StreamDeckControl.protocolVersion` on the Swift side. CI fails the PR if they diverge.
The plugin builds, carries its icons, and packages into a `.streamDeckPlugin`; what is
still outstanding is verification on real hardware and the Marketplace submission itself.

## Transport & auth

Reuses `WebSocketServerService`, with a distinct role and credential at the
handshake. A control client presents `wolfwave.control.<hex>` using the **Stream
Deck Control Token** from Settings. The server accepts that role only from a
literal loopback IP (`127/8` or `::1`) and revalidates the selected subprotocol
before receiving frames. OBS uses a separate `wolfwave.overlay.<hex>` token that
may receive broadcasts over the LAN but can never run commands. There is no
per-command token (`StreamDeckCommand.swift`).

A refused credential gets HTTP `400 Bad Request` (Network.framework's
`NWProtocolWebSocket.Response(status: .reject)`), and an accepted connection gets
`welcome` as soon as it is ready. The plugin relies on both: `400` reads as
"WolfWave rejected this token", while any other status, an upgrade that never
answers, or an open socket with no `welcome` within 5 s reads as "something
other than WolfWave is on this port" (`classifyHandshakeError` in
`apps/streamdeck/src/wolfwave/client.ts`). Keep them in step if either changes.

## Inbound command envelope

Text frame, JSON:

```json
{ "type": "command", "action": "skip", "protocol": 3, "args": {} }
```

- `type` must be `"command"`; anything else is ignored (no ack).
- `protocol` must equal `StreamDeckControl.protocolVersion` (currently `3`).
  A mismatch is rejected with `error:"protocol"` so an out-of-date plugin can show
  an "update" state. Bump the version on any breaking envelope change.
- `action` must be a known `StreamDeckAction`; unknown → `error:"unknown_action"`.
- `args` is optional (unused by v3 actions; reserved for future parameters).

Decoding is pure (`StreamDeckControl.parse`) and unit-tested
(`StreamDeckCommandTests`).

### Ack

Every command that runs (or is rejected) gets a reply on the same connection.
Acks carry no request id, so the plugin matches them by `action` in press
order. When an ack does not arrive within 5 s, the plugin closes that
connection and opens a new one rather than waiting for a late ack that could
be mistaken for the next press's; it never resends the command.

If the app's command handler is not installed yet, the reply is
`ok: false, error: "unavailable"`. Existing connections use a newly installed
handler on their next command.

Errors that can come back for any action:

- `protocol`: the client's protocol version does not match WolfWave's.
- `unknown_action`: the action token is not one WolfWave knows.
- `unauthorized`: the sender used the overlay-role credential, or is not on loopback.
- `disabled`: **Allow Stream Deck commands** (`FeatureFlags.streamDeckControlEnabled`) is off in Settings.
- `unavailable`: the command handler is not installed yet.

```json
{ "type": "ack", "action": "skip", "ok": true }
{ "type": "ack", "action": "skip", "ok": false, "error": "music" }
```

## v3 actions

| `action` | Effect | Fail `error` |
|---|---|---|
| `play_pause` | Apple Music play/pause | `unavailable` / `music` |
| `skip` | Advance the request queue, or skip to the next Music track when the request queue is idle | `unavailable` / `busy` / `empty` / `music`. `empty`: every queued request was unplayable and the queue drained. `music`: Music failed or the head request was kept for a retry |
| `hold_queue` / `resume_queue` | Song-request queue hold on/off | `unavailable` |
| `approve_next` | Approve the first pending request | `empty` / `full` |
| `clear_queue` | Clear the request queue, Music.app's queue, and the WolfWave Requests playlist | `unavailable` / `playlist-clear-failed` |
| `block_current` | Add current song title to the blocklist | `empty` |
| `overlay_toggle` | Hide/show playback cards while keeping the control connection alive | `unavailable` |
| `announce_song` | Post the current track to Twitch chat | `twitch` / `empty` |
| `reject_current` | Skip the current request and announce it after a successful skip | `unavailable` / `empty` / `busy` / `music` |
| `block_requester` | Blocklist whoever requested the playing song | `empty` |
| `cycle_audience` | Advance the request audience, wrapping | `unavailable` |

`playlist-clear-failed` means the request queue was cleared but the WolfWave
Requests playlist was not.

`clear_queue` and `block_requester` are the actions the plugin gates behind a hold. The wire
protocol is unchanged — the app runs whatever it receives — but the plugin
will not send them on a tap. Any other client is free to send them outright.

### Removed in v3

`discord_toggle`, `music_sync_toggle`, and `cycle_theme` were dropped. All three
flipped a set-once preference, and a deck slot is worth more than a key pressed
twice a year. A v2 plugin sending one now gets `error: "unknown_action"`, and a
v2 plugin at all gets `error: "protocol"` first.

Volume and other dial-shaped controls are still deferred: they want an encoder
surface (`setFeedback`) rather than a key, which this contract does not model.

## Outbound state broadcasts

Pushed to every connected client so counter/health keys render without polling:

```json
{ "type": "queue_state", "data": { "count": 3, "pending": 1, "held": false, "audience": "everyone" } }
{ "type": "health", "data": { "music": true, "twitch": true, "discord": false, "discordState": "disconnected", "overlay": true } }
```

`audience` is the raw `RequestAudience` value (`everyone`, `subscribers`,
`vipsAndSubs`, `modsOnly`), in that order — the cycle key walks the list, so the
order is part of the contract. A client that doesn't recognise a value should
fall back to `everyone`.

`held` reflects real hold state (`SongRequestService.isHoldEnabled`), so a hold
key renders from the app rather than tracking its own optimistic toggle — hold
is changeable from the tray, chat (`!hold`), and Settings, and a plugin-local
guess drifts the moment it's used from any of those.

Fired on: request-queue changes (`SongRequestQueueChanged`), hold changes
(`SongRequestHoldChanged`), Twitch connect/disconnect, Discord IPC
connect/disconnect, a new client connecting, and after any successful command.

`discord` is the live IPC state: `true` only when the integration is enabled
**and** `DiscordRPCService` reports `connected`. `discordState` is the reason
behind a `false`: `off` (the streamer turned it off), `connecting`, or
`disconnected` (on, but Discord isn't running or the socket dropped). A key
that wants "broken" to look different from "switched off" reads `discordState`;
a client that doesn't know the field can keep reading the boolean.

Outbound broadcasts are additive-compatible: a client that doesn't know a field
ignores it, so adding one here does **not** require a `protocolVersion` bump.
The version gates the *inbound* command envelope only.

## Files

- `Services/WebSocket/StreamDeckCommand.swift` — `StreamDeckAction`,
  `StreamDeckCommand`, `CommandAck`, `StreamDeckControl.parse` (pure, tested).
- `Services/WebSocket/WebSocketServerService.swift` — `onCommand` handler +
  `setCommandHandler`, `broadcastQueueState` / `broadcastHealth`.
- `Services/WebSocket/WebSocketServerService+Connections.swift` — inbound
  decode/ack in `receiveMessage`, and the per-frame role + loopback gate
  (`allowsCommands`).
- `Services/WebSocket/WebSocketServerService+Lifecycle.swift` — `executeCommand`,
  which runs a command through the installed handler (`unavailable` when none).
- `Core/AppDelegate+StreamDeck.swift` — `handleStreamDeckCommand` (action →
  service), `broadcastStreamDeckState`.
- `Core/AppDelegate+Services.swift` — installs the handler, wires broadcast
  triggers.
- `Services/SongRequest/SongBlocklist.swift` — `isBlockedRequester`, backing
  `block_requester`; `Core/BlocklistItem.swift` carries the `.requester` type.
- `Services/SongRequest/SongRequestAccess.swift` — `RequestAudience.next`,
  backing `cycle_audience`.
- `WolfWaveTests/StreamDeckCommandTests.swift` — parse + ack coverage.
- `WolfWaveTests/RequesterBlocklistTests.swift` — requester blocking and the
  audience cycle.

## Manual end-to-end check

With the server enabled and Music playing, connect from the same Mac using the
`wolfwave.control.<hex>` subprotocol (copy the Stream Deck Control Token from
Settings → Stream Deck), send
`{"type":"command","action":"skip","protocol":3}`, and confirm the ack frame
plus the track skipping. Watch for `queue_state` / `health` frames
on request-queue and connection changes.
