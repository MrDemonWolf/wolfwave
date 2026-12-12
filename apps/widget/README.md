# `apps/widget`: OBS Overlay Source

The OBS Browser Source widget that renders the now-playing card. Source of
truth for `apps/native/WolfWave/Resources/widget.html`, the file the native
app bundles and `WidgetHTTPService` serves.

## Architecture

```
            ┌──────────────────────────┐
            │ design-system/tokens.json│
            └────────────┬─────────────┘
                         │ bun run tokens
                         ▼
       apps/native/WolfWave/Resources/widget-tokens.generated.js
                         │
        ┌────────────────┼─────────────────┐
        │                │                 │
        ▼                ▼                 ▼
 src/widget.html  src/widget.css   (read at build)
        │                │
        │      tailwindcss CLI
        │                │
        │                ▼
        │         dist/widget.css ──┐
        │                           │
 src/widget.ts                      │
        │                           │
   Bun.build (IIFE)                 │
        │                           │
        ▼                           │
   dist/widget.js ──────────────────┤
                                    │
                          build.ts inlines all 3
                                    │
                                    ▼
       apps/native/WolfWave/Resources/widget.html (committed)
```

## Message contract

Frozen by the Swift tests `WebSocketServerServiceTests` /
`WidgetHTTPServiceTests`. Adding fields server-side is safe; renaming
existing fields requires a coordinated change.

| Type | Payload | Cadence |
|------|---------|---------|
| `welcome` | `{ server, version }` (top-level fields, no `data`) | Once on connect |
| `now_playing` | `{ track, artist, album, duration, elapsed, isPlaying, artworkURL }` | Track change |
| `progress` | `{ elapsed, duration, isPlaying }` | ~1 Hz |
| `playback_state` | `{ isPlaying, track?, artist?, album? }` | State change |
| `widget_config` | `{ theme, layout, textColor, backgroundColor, fontFamily }` | Settings change |
| `overlay_visibility` | `{ visible }` | On connect, and when the overlay is hidden or shown (the Stream Deck `overlay_toggle` key) |
| `queue_upcoming` | `{ items: [{ title, requesterUsername }] }`, at most 3 | On connect, and when the request queue changes. Drawn only with `?queueTicker=1` |

## Themes + layouts

Both live in `design-system/tokens.json` under `widget.themes` and
`widget.layouts`. Edit there, then `bun run tokens` to regenerate the JS
bundle, then `bun run --filter widget build` to roll a new widget.html.

Runtime switching: themes are NOT compiled into utility variants; the theme
and layout arrive at runtime via `widget_config` WebSocket messages, driven by
the app's Stream Widgets settings. There is no URL param for them.

`tokens.json` currently defines six themes (`Default`, `Dark`, `Light`, `Glass`,
`Neon`, plus the hidden internal `WolfWave`) and five layouts (`Horizontal`,
`Vertical`, `Compact`, `Vinyl`, `Classic`). Only the first five themes are
user-selectable in the app.

These are the only URL params the widget reads:

| Param | Read as | Effect |
|---|---|---|
| `port` / `wsPort` | string, defaults `8765` | WebSocket port. `port` wins if both are set. |
| `duration` | number, defaults `0` | Autohide seconds. `0` disables autohide. |
| `hideAlbumArt` | presence | Drops the album art from every layout. Bare `?hideAlbumArt` is enough. |
| `queueTicker` | exact `1` | Opt-in queue ticker panel. See below. |
| `token` | string | Overlay token for the WebSocket handshake. WolfWave injects it only when the page is fetched from this Mac through a literal local address (`localhost`, `127.x.x.x`, `[::1]`). A `file://` copy or a page served to the LAN (second-PC OBS, a phone) gets none, so it needs `?token=`. An injected token wins over `?token=`, so a stale query on a localhost URL can't pin the overlay to an old token. |
| `preview` | presence | Settings-preview mode: no WebSocket, and nothing draws until the host calls `window.WWPreview.track(sample)`. `window.WWPreview.config(draft)` applies appearance drafts. The native preview sets `window.__WW_PREVIEW__` instead of using this param. |

`queueTicker` is the one param that requires a literal `1`. That is deliberate:
`?queueTicker=0`, `?queueTicker=false`, and a bare `?queueTicker` all stay off, so
no existing OBS scene changes behavior on upgrade. The ticker ships as an
independent fixed-position panel and is not part of any layout.

> **Glass theme + OBS:** `backdrop-filter` cannot sample the video behind an
> OBS Browser Source (the page backdrop is just transparent alpha), so Glass
> ships an opaque-enough `containerBg` + subtle `textShadow` to stay legible
> over bright footage. Don't thin those out based on how it looks in a normal
> browser tab.

## Dev loop

```bash
# regenerate tokens (only when tokens.json changes)
bun run tokens

# rebuild widget (from the repo root)
make widget
# …or equivalently:
bun run --filter widget build
```

The generated `apps/native/WolfWave/Resources/widget.html` is committed to the
repo and shipped by the native app as-is; Xcode no longer rebuilds it. Commit
the regenerated `widget.html` alongside any change under `apps/widget/`; CI
runs the build and fails the PR on drift.

Then open the generated HTML directly to spot-check:

```bash
open apps/native/WolfWave/Resources/widget.html
```

…or open `http://localhost:<port>/` with the native app running for a live
WebSocket feed (theme/layout follow the app's Stream Widgets settings).

## Tests

```bash
bun run --filter widget test     # or: cd apps/widget && bun test
```

`tests/widget.test.ts` loads `src/widget.ts` into a happy-dom window with a
fake `WebSocket` and drives it with the same frames the native server sends.
It covers rendering, idle clearing, malformed and oversized frames, theme and
layout config, reconnect backoff, a hostile artwork URL, and port validation.

## Hardening notes

- **Frames are untrusted.** `parseMessage` drops frames over 64 KB, non-JSON,
  unknown types, and wrongly shaped payloads before any handler runs.
- **Artwork.** Only absolute `https:` URLs without credentials are used;
  anything else falls back to the WolfWave mark.
- **Port.** `?port=` / `?wsPort=` must be 1-65535 in plain digits, otherwise
  `8765`.
- **Reconnect.** Exponential backoff from 1s, capped at 10s, with 0.75-1.25x
  jitter. A `WebSocket` constructor failure schedules a retry too.

## Transitions

The container moves between four states (full machine documented in
`src/widget.ts → TRANSITIONS`):

| Trigger | From → To | Timing |
|---------|-----------|--------|
| play | hidden → entering → visible | 600ms, bouncy cubic-bezier |
| stop | visible → exiting → hidden | 500ms, calm cubic-bezier |
| skip (same playing state) | inner crossfade only | 280ms total |
| stop | progress bar drains to 0% | 400ms ease-out |

The container animation does **not** re-trigger on track skip. That's
deliberate; otherwise rapid skips strobe the stream.

Entrances and exits animate opacity and transforms, avoiding an animated blur
over the whole card. Unchanged snapshots and appearance drafts preserve the
existing DOM, so artwork and Vinyl rotation do not restart. OBS and the macOS
Settings preview use the same generated renderer; the preview opens no socket
and runs no progress timer. Reduced motion removes transitions and Vinyl spin.

Preset text colors meet WCAG AA in the black/white scene contrast regression
check, including the decorative noise layer. Custom text/background overrides
still need checking against the actual OBS scene. Streamers should scale the
browser source for their output resolution so small time labels remain legible.

## Code map

| File | Purpose |
|------|---------|
| `src/widget.html` | HTML shell with `%%TAILWIND_CSS%%` / `%%TOKENS_JS%%` / `%%WIDGET_JS%%` placeholders |
| `src/widget.css` | Tailwind directives + custom state classes (transitions, progress, decorative layers) |
| `src/widget.ts` | All runtime: state, transitions, WS, message dispatch, render |
| `tailwind.config.ts` | Token-driven theme extension; preflight + container disabled |
| `build.ts` | Bundles JS, runs Tailwind, inlines into the template, writes the output file |
