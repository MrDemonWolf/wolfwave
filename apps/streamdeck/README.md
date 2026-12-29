# WolfWave Stream Deck Plugin

Elgato Stream Deck plugin for WolfWave (WW-45, Phase B). Consumes the
bidirectional control API shipped in Phase A — see
[`apps/native/docs/streamdeck-control-api.md`](../native/docs/streamdeck-control-api.md),
which is the authoritative contract for everything in `src/wolfwave/`.

## Layout

| Path | What |
|---|---|
| `src/wolfwave/protocol.ts` | Pure wire layer: action tokens, command envelope, inbound frame decode, token subprotocol. TypeScript mirror of `StreamDeckCommand.swift`. |
| `src/wolfwave/state.ts` | Pure reducer folding inbound frames into the state keys render from. |
| `src/wolfwave/client.ts` | The single shared WebSocket: reconnect backoff, ack correlation (an ack timeout retires the socket and reconnects, so a late ack can't reach the next press; the command is never resent), handshake and `welcome` timeouts, and why an attempt failed (`rejected` for HTTP 400, `unexpected` for anything else that answers). |
| `src/actions/base.ts` | Shared key behaviour — subscribe on appear, send on press, paint connection states. |
| `src/actions/index.ts` | One class per manifest action. |
| `src/marquee.ts` | Scrolls a title that doesn't fit the Now Playing key, one shared timer per key. |
| `src/connection-status.ts` | Pure mapping from client state to the message relayed to the Property Inspector (`connected` / `rejected` / `unexpected` / `outdated` ...). |
| `src/plugin.ts` | Entry point: registers actions, applies global settings. |
| `com.mrdemonwolf.wolfwave.sdPlugin/` | The plugin bundle Stream Deck loads (manifest, Property Inspector, built output). |

One socket is shared by every key. WolfWave broadcasts `queue_state` and
`health` to all connected clients, so a socket per key would multiply the
broadcast fan-out for no benefit.

## Commands

```bash
bun run --filter streamdeck build
```

```bash
bun run --filter streamdeck test
```

```bash
bun run --filter streamdeck typecheck
```

```bash
bun run --filter streamdeck icons
```

```bash
bun run --filter streamdeck pack
```

```bash
bun run --filter streamdeck pack:app
```

`build` bundles `src/plugin.ts` into `com.mrdemonwolf.wolfwave.sdPlugin/bin/plugin.js`
targeting Node, because Stream Deck runs `CodePath` under its own bundled Node
rather than Bun. The output is gitignored — it is rebuilt, not committed.

`pack` builds, then wraps the bundle into
`dist/com.mrdemonwolf.wolfwave.streamDeckPlugin`, the file the Elgato
Marketplace takes. It validates the manifest and every asset it references, so
CI runs it as the shippability check. Note that it rewrites `manifest.json` in
the Elgato CLI's own formatting; that formatting is what is committed, so a pack
run leaves the tree clean.

`pack:app` (also `make streamdeck-plugin`) packs a staged copy into
`apps/native/WolfWave/Resources/WolfWave.streamDeckPlugin`, the file WolfWave's
Install Plugin button opens. Its version is WolfWave's version plus the commit
count, so each app update carries a newer plugin. The file is gitignored; app
builds make it, and release signing fails without it.

## Connect link

WolfWave's Connect button opens
`streamdeck://plugins/message/com.mrdemonwolf.wolfwave/connect?streamdeck=hidden#token=<token>&port=<port>`.
`src/deep-link.ts` parses it. `plugin.ts` dials with both and, once WolfWave
accepts them, saves them as global settings, the same place the settings panel
writes. If nothing accepts them within 10 seconds it goes back to the saved
ones. Any app can open such a link, so the plugin ignores it while it is already
connected.

## Icons

The art lives in `src/keyart.ts` — glyphs plus the composers that arrange them.
`scripts/generate-icons.ts` bakes the static manifest images from it, and the
actions import the same module to repaint keys live, so a key's live art and its
manifest fallback can never disagree.

Generated images land in `com.mrdemonwolf.wolfwave.sdPlugin/imgs/`. Unlike
`bin/`, these **are** committed: they are inputs, not build output. Regenerate
with `bun run --filter streamdeck icons` after changing `keyart.ts` or the brand
mark, and commit the result. CI fails the PR on drift.

Glyphs are authored once on a 24×24 grid and scaled per slot, so the action icon
and the key art can never disagree. They are one family: a single outline stroke
with round caps, art kept inside 3..21 on both axes, filled shapes with softened
corners, and interior details that do not thicken with the outline. Every glyph
is drawn for this plugin; none comes from an icon library.

| Key | Glyph |
|---|---|
| Play / Pause, Next Track | play triangle, pause bars, triangle and bar |
| Hold / Resume Queue | a three-line list with the verb beside it at full height: pause bars to hold, a play triangle to resume |
| Reject Request | the same list with an X |
| Approve Next | check |
| Clear Queue | trash can |
| Block Song | an eighth note with a "no" badge |
| Block Requester | a person with the same "no" badge |
| Show / Hide Overlay | a screen with a now-playing chip on it; the hidden state is the empty screen |
| Announce Song | speech bubble holding a note |
| Request Audience | one glyph per audience: two people (`ALL`), star (`SUB`), gem (`VIP`), shield (`MOD`) |
| Now Playing, Track Time | beamed notes, clock (action list and fallback art) |
| Connection status | broken link (`Offline`), key (`Token?`), turning arrow (`Update`) |

Every key shares one layout: a glyph zone over a label rail, with every action
word set at one size. Elgato's format rules drive the output:

| Slot | Format | Sizes | Style |
|---|---|---|---|
| Action `Icon` | PNG or SVG | 20×20, 40×40 (@2x) | monochrome `#FFFFFF`, transparent |
| State `Image` (key) | GIF, PNG or SVG | 72×72, 144×144 (@2x) | free |
| `CategoryIcon` | PNG or SVG | 28×28, 56×56 (@2x) | monochrome `#FFFFFF`, transparent |
| `Icon` (plugin) | **PNG only** | 256×256, 512×512 (@2x) | free |

Everything that accepts SVG ships as one SVG, so there is no @1x/@2x pair to keep
in sync. The plugin icon is the only raster file, rendered through resvg.

### Reading a key

A key is 72×72 and gets glanced at from across a room, so state is carried by the
whole key rather than by the glyph alone:

| Treatment | Means | Keys |
|---|---|---|
| Brand tile `#0FACED`, glyph knocked out navy | On / live | Overlay on, playing, queue held, links up |
| Amber tile `#F5A524` | Wants the streamer to act | Approve Next with requests pending |
| Red glyph on navy `#D92D42`, red rail | Blocks or removes | Clear Queue, Reject Request, Block Song, Block Requester |
| White glyph on navy | Available, currently off | everything else |
| Grey glyph `#73859F` | Nothing to act on | Approve Next with an empty queue, `Offline`, a paused Track Time |


Some keys paint themselves at runtime with `setImage` instead of using their
manifest state image, because no static file can carry a number, a word, or a
cover:

| Key | Live art |
|---|---|
| Hold / Resume Queue | queue glyph, `HOLD` or `RESUME`, and the queue depth as a large numeral, capped at `99+` |
| Approve Next | check, `APPROVE`, and the pending count on an amber rail when any are pending |
| Clear Queue | red trash, `CLEAR`, and the queue depth |
| Request Audience | the audience's own glyph (people, star, gem, shield), the audience word large (`ALL` / `SUB` / `VIP` / `MOD`), and four pips with one lit per step of the cycle; tiled once it is narrower than everyone |
| Now Playing | the track's album art, fetched and inlined as a data URI, with the title and artist scrolling across the bottom when they don't fit; shows a pause badge and falls back to the note glyph on navy |
| Track Time | the time large, a progress bar, and a rail word (`ELAPSED`, `LEFT`, or `PAUSED` with the time and bar greyed); press to switch, saved per key |

Those leave the Elgato title alone, so a user-set label survives, and Play /
Pause clears its title rather than writing the track into it. When the connection goes away, each key replaces live art with a connection
status image: a grey broken link over Offline, an amber key over Token?, or an
amber turning arrow over Update. It leaves the bottom title area clear so a
custom label cannot obscure the word.

### Hold to confirm

`clear_queue` and `block_requester` do not fire on press. `WolfWaveKeyAction`
exposes `holdToConfirmMs` (default `0` = fire on press); those two override it
to 800ms, and the base class times the gap between `keyDown` and `keyUp`,
because the Stream Deck payload carries no press duration. Timing goes through
`src/clock.ts` so tests control elapsed time rather than sleeping.

### Album art

`src/artwork.ts` fetches `artworkURL` (an iTunes CDN URL from WolfWave) and
inlines it as a data URI, since `setImage` takes no URLs. HTTPS only, bounded
size, bounded timeout, cached by URL, and every failure path returns
`undefined` so the key falls back to its glyph rather than throwing on air.

## Setup

1. Build, then symlink or copy `com.mrdemonwolf.wolfwave.sdPlugin/` into
   `~/Library/Application Support/com.elgato.StreamDeck/Plugins/`.
2. Restart the Stream Deck app.
3. Drop a WolfWave key onto a page, open its Property Inspector, and paste the
   **Stream Deck Control Token** from WolfWave: Settings → Stream Deck.
4. Leave the port alone unless you changed it in WolfWave. The host is fixed to
   `127.0.0.1`; command transport is intentionally same-Mac only.

Settings are global, not per-key: one WolfWave install serves every key, so the
control token is entered once. Protocol-v1 installs must copy this new token
after upgrading; the former shared token remains read-only for overlays.

## Key states

The base class paints these centrally, so no individual key can forget one:

| Phase | Key shows | Meaning |
|---|---|---|
| `disconnected` | grey broken link, `Offline` | No socket: retrying with capped backoff, or no token entered yet. A token WolfWave rejects (rotated, or the overlay token pasted by mistake) looks the same on the key; the Property Inspector says "WolfWave rejected this token". |
| `unauthorized` | amber key, `Token?` | Control token isn't 64 hex characters. Retrying won't help. A blank token shows `Offline` instead. |
| `outdated` | amber turning arrow, `Update` | WolfWave rejected the protocol version (`ack error:"protocol"`). |
| `connected` | per-key render | Live. |

## Protocol version

`PROTOCOL_VERSION` in `src/wolfwave/protocol.ts` must equal
`StreamDeckControl.protocolVersion` in the app. The action tokens in `ACTIONS`
are the raw values of the Swift `StreamDeckAction` enum, so renaming one is a
protocol change that requires bumping the version on both sides.
`tests/protocol.test.ts` pins the full v3 action set; it fails when the two
drift.

## Not yet done

Needs hardware or an Elgato account, so it cannot be completed or verified in
this repo:

- End-to-end verification on a physical Stream Deck or the Elgato simulator.
  Nothing here has been confirmed against real keys. Check the weakest
  assumption first: two keys bound to the same action, pressed in quick
  succession. Ack correlation is FIFO with no correlation id.
- Marketplace submission. The packaged `.streamDeckPlugin` is one `bun run
  --filter streamdeck pack` away; submitting it needs an Elgato Maker account.

Announce song and the now-playing key both shipped in protocol v3. What is still
deferred from WW-45 is the *dial* form of now playing: an encoder with album art
and rotation-bound volume. That wants `setFeedback`/`setFeedbackLayout` and an
app-side volume seam, neither of which exists yet.

User setup: [WolfWave Stream Deck guide](https://wolfwave.mrdemonwolf.dev/docs/streamdeck/).
