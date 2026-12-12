/* ═══════════════════════════════════════════════════════════════════════════
 *  WolfWave OBS Widget - Runtime
 * ═══════════════════════════════════════════════════════════════════════════
 *
 *  Goal of this file:
 *  -----------------
 *  Render a now-playing card driven by a WebSocket feed from the native
 *  WolfWave app (`WebSocketServerService.swift`). The card lives inside an
 *  OBS Browser Source, so it must:
 *
 *    • Boot fast and never appear blank (we show a placeholder while
 *      waiting for the first frame).
 *    • Be resilient to disconnects (auto-reconnect with exponential backoff).
 *    • Never re-trigger the bouncy entrance on every track skip - instead
 *      crossfade the inner content only.
 *    • Smoothly drain progress to zero when playback stops.
 *
 *  How the server talks to us:
 *  ---------------------------
 *  Seven message types arrive on the WS feed (schemas frozen by the Swift
 *  tests `WebSocketServerServiceTests`/`WidgetHTTPServiceTests`):
 *
 *    • now_playing     { track, artist, album, duration, elapsed, isPlaying, artworkURL }
 *    • progress        { elapsed, duration, isPlaying }                  // ~1Hz
 *    • playback_state  { isPlaying, track, artist, album }
 *    • widget_config   { theme, layout, textColor, backgroundColor, fontFamily, showUpNext? }
 *    • overlay_visibility { visible }
 *    • queue_upcoming  { items: [{ title, requesterUsername }] }         // max 3, opt-in ticker (`?queueTicker=1`)
 *    • welcome         { server, version }  (top-level, no `data`)       // handshake ack
 *
 *  We do NOT push back. This is a one-way feed.
 *
 *  Visual state machine:
 *  ---------------------
 *
 *      ┌────────────┐     play       ┌──────────────┐   next paint     ┌─────────────┐
 *      │ hidden     │ ─────────────▶ │ entering     │ ───────────────▶ │ visible     │
 *      └────────────┘                └──────────────┘                  └─────────────┘
 *             ▲                                                                │
 *             │                                                                │ stop / quit
 *             │                                                                ▼
 *             │            ┌──────────────┐    500ms timer      ┌──────────────┐
 *             └────────────┤ hidden       │ ◀──────────────────┤ exiting       │
 *                          └──────────────┘                    └───────────────┘
 *
 *  Track-change happens on the inner DOM only (.track-meta / .artwork swap
 *  classes), never re-triggering the container animation. This is what makes
 *  rapid skips feel calm on stream.
 *
 *  Section map (use Cmd-F):
 *    ╔ CONFIG / FALLBACKS ╗
 *    ╔ STATE              ╗
 *    ╔ TYPES              ╗
 *    ╔ HELPERS            ╗
 *    ╔ THEME + LAYOUT     ╗
 *    ╔ PROGRESS LOOP      ╗
 *    ╔ TRANSITIONS        ╗
 *    ╔ RENDER             ╗
 *    ╔ WEBSOCKET          ╗
 *    ╔ MESSAGE HANDLERS   ╗
 *    ╔ BOOT               ╗
 * ═══════════════════════════════════════════════════════════════════════════ */

declare global {
  interface Window {
    WW_TOKENS?: WWTokens;
    // In-app Settings preview bridge. Defined only in preview mode (see
    // `setupPreview`). The native `WidgetAppearancePreview` (WKWebView) drives
    // the real renderer through this hook instead of a WebSocket feed, so the
    // settings preview is pixel-identical to the live overlay.
    WWPreview?: {
      config(cfg: Partial<WidgetConfig>): void;
      track(t: Partial<NowPlaying>): void;
    };
    // Set to `true` by the native preview host via a document-start user script,
    // before this bundle runs. Switches the boot path from WebSocket to preview.
    __WW_PREVIEW__?: boolean;
  }
}

/* ╔════════════════════════════════════════════════════════════════════════╗
 * ║  CONFIG / FALLBACKS                                                    ║
 * ╚════════════════════════════════════════════════════════════════════════╝
 *
 *  URL-derived config + the design-system fallback shim. The shim only kicks
 *  in if `widget-tokens.generated.js` failed to load (file:// or stale build),
 *  so the widget never throws - it falls back to the Default theme/layout.
 */

const params = new URLSearchParams(location.search);
const DEFAULT_WS_PORT = "8765";

/**
 * Resolve the WebSocket port from the URL. Only 1-65535 written as plain
 * digits is accepted; anything else (`abc`, `80/evil`, `0`, `99999`, `-1`)
 * falls back to the default instead of being spliced into the socket URL.
 */
function resolveWsPort(raw: string | null): string {
  if (raw && /^\d{1,5}$/.test(raw)) {
    const n = Number(raw);
    if (n >= 1 && n <= 65535) return String(n);
  }
  return DEFAULT_WS_PORT;
}

const wsPort = resolveWsPort(params.get("port") || params.get("wsPort"));
const requestedAutohide = Number(params.get("duration") || "0");
const autohide =
  Number.isFinite(requestedAutohide) && requestedAutohide > 0
    ? requestedAutohide
    : 0;
const hideAlbumArt = params.has("hideAlbumArt");
// Opt-in only: no existing streamer's OBS scene should change on upgrade.
// Ships as an independent fixed-position panel, not part of any layout.
// Exact "1" required so `?queueTicker=0`/`=false`/bare `?queueTicker` stay off.
const queueTickerFromURL = params.get("queueTicker") === "1";

// Auth token. `WidgetHTTPService` substitutes the live token for the
// `__WOLFWAVE_TOKEN__` sentinel when it serves this file over loopback, and that
// injected token beats any `?token=`: it is always the current one, so a stale
// query left on a localhost URL cannot pin the overlay to a regenerated token.
// When nothing was injected (a LAN page, or file://) the `?token=` query is used.
//
// Why a subprotocol header instead of a query-param token?
// The Swift WebSocket server (`WebSocketServerAuthTests`) enforces the token
// via `Sec-WebSocket-Protocol: wolfwave.overlay.<hex>`. Query-param tokens are
// fine for the HTTP page fetch but not for the WS upgrade itself.
const injectedToken = "__WOLFWAVE_TOKEN__";
const wasInjected = injectedToken.indexOf("__") !== 0;
const wsToken = wasInjected ? injectedToken : params.get("token") || "";

const RECONNECT_BASE_MS = 1000;          // first reconnect at 1s
const RECONNECT_MAX_MS = 10_000;         // ceiling so we don't back off forever
const RECONNECT_JITTER_MIN = 0.75;       // delay is scaled by 0.75-1.25 so a
const RECONNECT_JITTER_MAX = 1.25;       // restart doesn't reconnect every source in lockstep
const MAX_MESSAGE_CHARS = 64 * 1024;     // real frames are well under 2 KB
const ENTER_DURATION_MS = 600;
const EXIT_DURATION_MS = 500;
const SWAP_HALF_MS = 140;                // 1/2 of total 280ms swap budget
const PROGRESS_UPDATE_INTERVAL_MS = 100;  // 10Hz is smooth without a 60Hz JS loop
const TIME_UPDATE_INTERVAL_MS = 1000;
const reducedMotionQuery =
  typeof window.matchMedia === "function"
    ? window.matchMedia("(prefers-reduced-motion: reduce)")
    : null;

// Design-system token shim. Identical shape to what `generate.ts` emits, used
// only when the generated bundle didn't load (defensive).
const WW_TOKENS: WWTokens =
  (typeof window !== "undefined" && window.WW_TOKENS) || ({} as WWTokens);

const themePresets: Record<string, ThemePreset> = WW_TOKENS.themes || {
  Default: {
    containerBg: "transparent",
    containerBorder: "none",
    containerShadow: "0 0 4px rgba(0,0,0,1)",
    containerRadius: "12px",
    backdropFilter: "none",
    overlayBg: "rgba(0,0,0,0.72)",
    textPrimary: "#FFFFFF",
    textSecondary: "rgba(255,255,255,0.90)",
    textMuted: "rgba(255,255,255,0.85)",
    textShadow: "2px 2px 2px rgb(0 0 0)",
    progressTrackBg: "rgba(255,255,255,0.20)",
    progressFillBg: "#FFFFFF",
    showArtworkBlur: true,
  },
};

const layoutDimensions: Record<string, LayoutDims> = WW_TOKENS.layouts || {
  Horizontal: { maxWidth: 500, height: 100 },
  Vertical: { maxWidth: 220, height: 280 },
  Compact: { maxWidth: 350, height: 56 },
  Vinyl: { maxWidth: 260, height: 300 },
  Classic: { maxWidth: 440, height: 112 },
};

// Default config for `widget_config` messages. The native app pushes this
// shortly after `welcome` so we don't usually render with these values.
const defaultConfig: WidgetConfig = {
  theme: "Default",
  layout: "Horizontal",
  textColor: "#FFFFFF",
  backgroundColor: "#1A1A2E",
  fontFamily: "System Default",
};

/* ╔════════════════════════════════════════════════════════════════════════╗
 * ║  STATE                                                                 ║
 * ╚════════════════════════════════════════════════════════════════════════╝
 *
 *  All mutable state lives here in module scope. Kept flat (not a class) on
 *  purpose - this file ships as a tiny IIFE inside one HTML page.
 *
 *  Vital invariants:
 *    • `nowPlaying` is null until the first now_playing arrives.
 *    • `elapsedRef.timestamp` is wall-clock ms; we interpolate against it.
 *    • `visible` mirrors which container class is active (single source of
 *      truth for the transition state machine).
 */

let nowPlaying: NowPlaying | null = null;
let widgetConfig: WidgetConfig = { ...defaultConfig };
let elapsed = 0;
let elapsedRef: ElapsedRef = { value: 0, timestamp: 0, isPlaying: false };
let visible = false;
let overlayEnabled = true;
let pendingEnter = false;
let pageSuspended = false;
let awaitingAuthoritativeState = false;
let progressTimer: number | null = null;
let hideTimer: number | null = null;
let exitTimer: number | null = null;
let hideDeadline: number | null = null;
let autohideExpired = false;
let ws: WebSocket | null = null;
let reconnectTimer: number | null = null;
let reconnectAttempts = 0;
let hasReceivedTrack = false;
// `null` = no snapshot from the server yet (don't render anything, avoids a
// flash of the empty-queue state before `welcome`'s first reply). `[]` is a
// meaningful, confirmed value: "the queue is open."
let queueUpcoming: Array<{ title: string; requesterUsername: string }> | null = null;

// Progress-loop element cache. `updateProgress` runs at a restrained cadence;
// querying the DOM there would still add needless work inside OBS's renderer.
// `buildWidget` refreshes these after every innerHTML rebuild.
let fillEl: HTMLElement | null = null;
let knobEl: HTMLElement | null = null;
let elapsedTimeEl: HTMLElement | null = null;
let remainingTimeEl: HTMLElement | null = null;
let lastTimeUpdateAt = 0;
// Vinyl layout only: the circular progress ring. Driven by stroke-dashoffset
// instead of a transform, so it lives alongside `fillEl` in the timer. Null for
// every other layout. `ringCircumference` is cached from the circle's radius.
let ringEl: SVGCircleElement | null = null;
let ringCircumference = 0;
let renderedCardKey = "";

/* ╔════════════════════════════════════════════════════════════════════════╗
 * ║  TYPES                                                                 ║
 * ╚════════════════════════════════════════════════════════════════════════╝ */

interface NowPlaying {
  track: string;
  artist: string;
  album: string;
  duration: number;
  elapsed: number;
  isPlaying: boolean;
  artworkURL?: string | null;
}

interface ElapsedRef {
  value: number;
  timestamp: number;
  isPlaying: boolean;
}

interface WidgetConfig {
  theme: string;
  layout: string;
  textColor: string;
  backgroundColor: string;
  fontFamily: string;
  /** "Show Up Next on Overlay" in the app's Song Requests settings. */
  showUpNext?: boolean;
}

interface ThemePreset {
  containerBg: string;
  containerBorder: string;
  containerShadow: string;
  containerRadius: string;
  backdropFilter: string;
  overlayBg: string;
  textPrimary: string;
  textSecondary: string;
  textMuted: string;
  textShadow: string;
  progressTrackBg: string;
  progressFillBg: string;
  showArtworkBlur: boolean;
  fontFamily?: string;
}

interface LayoutDims {
  maxWidth: number;
  height: number;
}

interface WWTokens {
  themes?: Record<string, ThemePreset>;
  layouts?: Record<string, LayoutDims>;
}

type WSMessage =
  | { type: "now_playing"; data: NowPlaying }
  | { type: "progress"; data: { elapsed: number; duration: number; isPlaying: boolean } }
  | { type: "playback_state"; data: { isPlaying: boolean; track?: string; artist?: string; album?: string } }
  | { type: "widget_config"; data: Partial<WidgetConfig> }
  | { type: "overlay_visibility"; data: { visible: boolean } }
  | { type: "queue_upcoming"; data: { items: Array<{ title: string; requesterUsername: string }> } }
  | { type: "welcome" };

/* ╔════════════════════════════════════════════════════════════════════════╗
 * ║  HELPERS                                                               ║
 * ╚════════════════════════════════════════════════════════════════════════╝ */

/** Formats seconds as `m:ss`; negative or NaN input renders as `0:00`. */
function formatTime(secs: number): string {
  // Clamp negative/NaN input (a mid-stream elapsed glitch) to 0:00. Mirrors
  // the docs site's shared `lib/format-time.ts`; this copy stays local because
  // the widget compiles to a self-contained committed artifact.
  const safe = Math.max(0, Math.floor(secs)) || 0;
  const m = Math.floor(safe / 60);
  const s = safe % 60;
  return m + ":" + String(s).padStart(2, "0");
}

/**
 * Validate an artwork URL from the feed. Only an absolute `https:` URL with no
 * embedded credentials passes; everything else (`javascript:`, `data:`,
 * `http:`, relative, malformed) returns null and the card shows the WolfWave
 * fallback mark. Returns the parsed `href`, which the URL parser has already
 * percent-encoded for quotes and whitespace; callers still run it through
 * `escapeHtml` before placing it in markup.
 */
function safeArtworkURL(raw: unknown): string | null {
  if (typeof raw !== "string" || raw.length === 0 || raw.length > 2048) return null;
  try {
    const url = new URL(raw);
    if (url.protocol !== "https:") return null;
    if (url.username || url.password) return null;
    return url.href;
  } catch {
    return null;
  }
}

/**
 * HTML-escape user-supplied strings (track/artist/album come from Music.app
 * metadata, which is effectively untrusted). Replaces `& < > " '` with
 * entities. NOT a full sanitizer - only safe inside text nodes and quoted
 * attribute values, not in URLs or unquoted attribute contexts.
 */
function escapeHtml(str: string): string {
  return String(str)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

/**
 * Allowlist of CSS color keywords the config may use besides the regex forms.
 * Anything outside this set plus the hex/rgb/hsl regex below is rejected so a
 * malicious `widget_config` cannot inject a value that breaks out of the
 * inline `style="…"` attributes we concatenate at render time.
 */
const NAMED_COLORS = new Set([
  "transparent",
  "currentcolor",
  "inherit",
  "black",
  "white",
  "red",
  "green",
  "blue",
  "yellow",
  "orange",
  "purple",
  "pink",
  "gray",
  "grey",
  "cyan",
  "magenta",
  "none",
]);

// Strict CSS color shapes: #rgb / #rgba / #rrggbb / #rrggbbaa, rgb()/rgba(),
// hsl()/hsla(). No url(), no semicolons, no quotes - those can't appear here.
const COLOR_RE =
  /^#(?:[0-9a-f]{3,4}|[0-9a-f]{6}|[0-9a-f]{8})$|^rgba?\(\s*[\d.,%\s/]+\)$|^hsla?\(\s*[\d.,%\s/deg]+\)$/i;

/**
 * Validate a config-supplied color against the allowlist. Returns the trimmed
 * value when safe, otherwise `null` so the caller falls back to the preset.
 */
function safeColor(value: string | undefined): string | null {
  if (!value) return null;
  const v = value.trim();
  if (v.length === 0 || v.length > 64) return null;
  if (NAMED_COLORS.has(v.toLowerCase())) return v;
  if (COLOR_RE.test(v)) return v;
  return null;
}

/** Maps a configured font name to a CSS `font-family` value, stripping characters that could break out of the quoted name. Falls back to the system stack. */
function resolveFontFamily(name: string | undefined): string {
  if (!name || name === "System Default" || name === "System") {
    return '-apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif';
  }
  // Strip double-quotes (and any chars that could break out of the quoted
  // family name or the inline style attribute) before wrapping in quotes.
  const cleaned = name.replace(/["';{}<>]/g, "").trim();
  if (cleaned.length === 0) {
    return '-apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif';
  }
  return '"' + cleaned + '", sans-serif';
}

/* ╔════════════════════════════════════════════════════════════════════════╗
 * ║  THEME + LAYOUT                                                        ║
 * ╚════════════════════════════════════════════════════════════════════════╝
 *
 *  resolveTheme() merges a preset with user overrides. Only the themes whose
 *  native settings UI exposes the color pickers accept overrides. The others
 *  are author-curated and stay opaque.
 */

// Themes whose text/background colors the user can override. Mirrors the
// `customizable` set in `design-system/scripts/generate.ts` (which drives the
// native `userCustomizable` flag that enables/disables the color pickers). Keep
// these in sync. (The native "Default, Glass, and WolfWave …" picker caption is
// stale; the actual gate excludes WolfWave, so the widget excludes it too.)
const THEMES_ALLOWING_OVERRIDE = new Set(["Default", "Glass"]);

/** Merges the selected theme preset with user color overrides (only for themes in `THEMES_ALLOWING_OVERRIDE`) and escapes values for innerHTML attribute use. */
function resolveTheme(config: WidgetConfig): ThemePreset {
  const preset = themePresets[config.theme] || themePresets["Default"];
  const resolved: ThemePreset = { ...preset };
  // The font stack contains double quotes (e.g. `"Segoe UI"`); buildWidget
  // splices `theme.fontFamily` straight into double-quoted `style="…"`
  // attributes via innerHTML, so escape it here. The browser unescapes the
  // entities when it parses the attribute, so the rendered font is unchanged.
  resolved.fontFamily = escapeHtml(resolveFontFamily(config.fontFamily));
  if (THEMES_ALLOWING_OVERRIDE.has(config.theme)) {
    // NOTE: the `widget_config` wire format carries no presence info. The
    // native server (`WebSocketServerService.swift`) always sends `textColor`
    // and `backgroundColor`, defaulting to `defaultConfig` values when the user
    // hasn't picked one, and `handleMessage` back-fills any missing field from
    // `defaultConfig`. So "did the user actually choose this color?" can't be
    // answered here without a contract change (a separate "color was set" flag,
    // or sending the field only when chosen). Until that lands we keep the
    // default-equality heuristic: a value equal to the default is treated as
    // "unset" and falls back to the preset. This means a deliberate selection
    // that equals the default (e.g. white text on Glass) is not applied (a
    // known limitation). Dropping the check instead would regress Default's
    // overlay to opaque `#1A1A2E` for every uncustomized user, which is worse.
    const textColor = safeColor(config.textColor);
    if (textColor && textColor !== defaultConfig.textColor) {
      resolved.textPrimary = textColor;
      resolved.textSecondary = textColor;
      resolved.progressFillBg = textColor;
    }
    const bgColor = safeColor(config.backgroundColor);
    if (bgColor && bgColor !== defaultConfig.backgroundColor) {
      resolved.overlayBg = bgColor;
    }
  }
  return resolved;
}

/* ╔════════════════════════════════════════════════════════════════════════╗
 * ║  PROGRESS LOOP                                                         ║
 * ╚════════════════════════════════════════════════════════════════════════╝
 *
 *  Why interpolate client-side instead of trusting per-tick server pushes?
 *  The server emits `progress` at ~1Hz to save bandwidth, but the progress
 *  indicator still benefits from interpolation. We anchor on the latest
 *  server elapsed and update progress at 10Hz while labels remain at 1Hz.
 *
 *  Formula:   elapsed = elapsedRef.value + (Date.now() - elapsedRef.timestamp) / 1000
 *
 *  When the server sends a new `progress` we re-anchor so any drift is
 *  corrected within at most one lightweight timer interval.
 */

/** True while the page is hidden or suspended (`pagehide`); timers and the socket are paused in that state. */
function isPageInactive(): boolean {
  return pageSuspended || document.hidden;
}

/** Cancels the pending progress tick, if any. */
function stopProgressLoop(): void {
  if (progressTimer !== null) {
    clearTimeout(progressTimer);
    progressTimer = null;
  }
}

/** True if the current layout rendered at least one element the progress loop updates. */
function hasProgressSurface(): boolean {
  return !!(fillEl || knobEl || ringEl || elapsedTimeEl || remainingTimeEl);
}

/** The single gate for the progress timer: only runs while the overlay is live, visible, playing, has a known duration, and has something to update. */
function shouldRunProgressLoop(): boolean {
  return (
    !isPreview() &&
    overlayEnabled &&
    !awaitingAuthoritativeState &&
    visible &&
    !isPageInactive() &&
    !!nowPlaying &&
    elapsedRef.isPlaying &&
    nowPlaying.duration > 0 &&
    hasProgressSurface()
  );
}

/** One progress step: re-derives `elapsed` from the last server anchor, repaints, then re-arms itself if the gate still holds. */
function progressTick(): void {
  progressTimer = null;
  if (!shouldRunProgressLoop()) return;

  const now = Date.now();
  const ref = elapsedRef;
  if (ref.timestamp > 0) {
    elapsed = ref.value + (now - ref.timestamp) / 1000;
  }
  updateProgress(now);

  if (shouldRunProgressLoop()) {
    progressTimer = window.setTimeout(progressTick, PROGRESS_UPDATE_INTERVAL_MS);
  }
}

/** Starts the loop if the gate allows it; a no-op when a tick is already pending. */
function startProgressLoop(): void {
  if (!shouldRunProgressLoop()) {
    stopProgressLoop();
    return;
  }
  if (progressTimer === null) progressTick();
}

/** Starts or stops the loop to match `shouldRunProgressLoop()`. Call after any state change that feeds the gate. */
function syncProgressLoop(): void {
  if (shouldRunProgressLoop()) startProgressLoop();
  else stopProgressLoop();
}

/* ╔════════════════════════════════════════════════════════════════════════╗
 * ║  TRANSITIONS                                                           ║
 * ╚════════════════════════════════════════════════════════════════════════╝
 *
 *  Container: enterWidget() / exitWidget() drive the four-state machine.
 *  Inner:     swapInner() runs the .track-meta + .artwork crossfade for
 *             track-change-while-visible. It DOES NOT touch the container.
 *
 *  Why double-RAF in enterWidget()?
 *  Setting `.widget-entering` then immediately swapping to `.widget-visible`
 *  in the same frame collapses the transition (no starting frame). The first
 *  RAF lets the browser commit `entering` styles, the second begins the
 *  transition into `visible`.
 */

/** Cancels the autohide timer but keeps `hideDeadline`, so hidden time still counts toward it. */
function clearHideTimer(): void {
  if (hideTimer !== null) {
    clearTimeout(hideTimer);
    hideTimer = null;
  }
}

/** Cancels the autohide timer and forgets the deadline. */
function clearAutohide(): void {
  clearHideTimer();
  hideDeadline = null;
}

/** Re-arms the autohide timer from `hideDeadline`; hides immediately if the deadline already passed. */
function resumeAutohide(): void {
  clearHideTimer();
  if (hideDeadline === null || !visible || isPageInactive()) return;

  const remainingMs = hideDeadline - Date.now();
  if (remainingMs <= 0) {
    autohideExpired = true;
    exitWidget(true);
    return;
  }
  hideTimer = window.setTimeout(() => {
    hideTimer = null;
    autohideExpired = true;
    exitWidget();
  }, remainingMs);
}

/** Starts a fresh autohide countdown (`?duration=` seconds); a no-op deadline of null when autohide is off. */
function beginAutohideCountdown(): void {
  clearHideTimer();
  autohideExpired = false;
  hideDeadline = autohide > 0 ? Date.now() + autohide * 1000 : null;
  resumeAutohide();
}

/** Puts the container in its terminal `widget-hidden` state and clears the drain classes. */
function settleWidgetHidden(el: HTMLElement): void {
  el.classList.remove(
    "placeholder",
    "widget-entering",
    "widget-visible",
    "widget-exiting",
  );
  el.classList.add("widget-hidden");
  fillEl?.classList.remove("draining");
  knobEl?.classList.remove("draining");
  exitTimer = null;
}

function enterWidget(): void {
  if (!overlayEnabled || awaitingAuthoritativeState) return;
  if (isPageInactive()) {
    pendingEnter = !!nowPlaying;
    return;
  }

  const el = document.getElementById("widget");
  if (!el) return;
  pendingEnter = false;
  visible = true;

  if (exitTimer !== null) {
    clearTimeout(exitTimer);
    exitTimer = null;
  }

  el.classList.remove(
    "placeholder",
    "widget-hidden",
    "widget-exiting",
    "widget-visible",
  );
  el.classList.add("widget-entering");

  if (reducedMotionQuery?.matches) {
    el.classList.remove("widget-entering");
    el.classList.add("widget-visible");
  } else {
    // Double-RAF so the starting frame commits before we begin animating.
    requestAnimationFrame(() => {
      requestAnimationFrame(() => {
        // exitWidget() may have run inside this ~2-frame window (e.g. a
        // now_playing immediately followed by a stop). Adding widget-visible
        // then would win the cascade over widget-hidden and pin a dead card
        // on stream, so bail out.
        if (!visible) return;
        el.classList.remove("widget-entering");
        el.classList.add("widget-visible");
      });
    });
  }

  beginAutohideCountdown();
  syncProgressLoop();
}

/** Runs the exit transition. `immediate` (or reduced motion, an inactive page, or never having been visible) skips the animation and settles hidden at once. */
function exitWidget(immediate = false): void {
  const wasVisible = visible;
  visible = false;
  pendingEnter = false;
  stopProgressLoop();
  clearAutohide();

  const el = document.getElementById("widget");
  if (!el) return;

  if (exitTimer !== null) {
    clearTimeout(exitTimer);
    exitTimer = null;
  }

  if (!wasVisible || immediate || reducedMotionQuery?.matches || isPageInactive()) {
    settleWidgetHidden(el);
    return;
  }

  el.classList.remove("placeholder", "widget-hidden", "widget-entering", "widget-visible");
  el.classList.add("widget-exiting");

  // Drain progress bar so it doesn't look frozen mid-way during the fade.
  if (fillEl) {
    fillEl.classList.add("draining");
    fillEl.style.transform = "scaleX(0)";
  }
  if (knobEl) {
    knobEl.classList.add("draining");
    knobEl.style.left = "0%";
  }

  exitTimer = window.setTimeout(() => {
    settleWidgetHidden(el);
  }, EXIT_DURATION_MS);
}

/**
 * Crossfade .track-meta + .artwork between two renders. Runs only when
 * a new track arrives while the container is already visible - keeps the
 * stream calm during rapid skips.
 */
function swapInner(rebuild: () => void): void {
  if (reducedMotionQuery?.matches) {
    rebuild();
    return;
  }

  const meta = document.querySelector(".track-meta") as HTMLElement | null;
  const art = document.querySelector(".artwork") as HTMLElement | null;

  // Nothing mounted yet → just rebuild.
  if (!meta && !art) {
    rebuild();
    return;
  }

  meta?.classList.add("swap-out");
  art?.classList.add("swap-out");

  setTimeout(() => {
    rebuild();
    // The DOM is fresh after rebuild - re-query.
    const newMeta = document.querySelector(".track-meta") as HTMLElement | null;
    const newArt = document.querySelector(".artwork") as HTMLElement | null;
    newMeta?.classList.add("swap-in");
    newArt?.classList.add("swap-in");
    requestAnimationFrame(() => {
      requestAnimationFrame(() => {
        newMeta?.classList.remove("swap-in");
        newArt?.classList.remove("swap-in");
      });
    });
  }, SWAP_HALF_MS);
}

/* ╔════════════════════════════════════════════════════════════════════════╗
 * ║  RENDER                                                                ║
 * ╚════════════════════════════════════════════════════════════════════════╝
 *
 *  updateProgress() - runs at 10Hz; time labels are capped at 1Hz.
 *  buildWidget()    - full innerHTML rebuild on track change OR config change.
 *
 *  Why innerHTML? The widget is small and themes can change everything
 *  (layout, colors, decorative layers). A diffing renderer would cost more
 *  code than the entire file.
 */

/** Paints the progress fill, knob, and ring from `elapsed`. The time labels are throttled to once per `TIME_UPDATE_INTERVAL_MS`. */
function updateProgress(now = Date.now()): void {
  if (!nowPlaying) return;
  const duration = nowPlaying.duration || 0;
  if (duration <= 0) return; // no bar/time row rendered for unknown durations

  const rawFraction = elapsed / duration;
  const fraction = Number.isFinite(rawFraction)
    ? Math.max(0, Math.min(rawFraction, 1))
    : 0;
  const progress = fraction * 100;
  if (fillEl && !fillEl.classList.contains("draining")) {
    fillEl.style.transform = "scaleX(" + fraction + ")";
  }
  if (knobEl && !knobEl.classList.contains("draining")) {
    knobEl.style.left = progress + "%";
  }
  if (ringEl) {
    // Ring fills clockwise from 12 o'clock (the SVG is rotated -90deg in CSS).
    ringEl.style.strokeDashoffset = String(ringCircumference * (1 - fraction));
  }

  if (now - lastTimeUpdateAt < TIME_UPDATE_INTERVAL_MS) return;
  const remaining = Math.max(duration - elapsed, 0);
  if (elapsedTimeEl) elapsedTimeEl.textContent = formatTime(elapsed);
  if (remainingTimeEl) remainingTimeEl.textContent = "-" + formatTime(remaining);
  lastTimeUpdateAt = now;
}

/** Rebuilds the card's DOM from `nowPlaying`, the theme, and the layout. Full innerHTML rebuild by design; see the RENDER notes above. */
function buildWidget(): void {
  if (!nowPlaying) return;
  const el = document.getElementById("widget");
  if (!el) return;

  // Replayed snapshots and unchanged preview drafts must not reset artwork or Vinyl motion.
  const cardKey = JSON.stringify([
    nowPlaying.track, nowPlaying.artist, nowPlaying.album, nowPlaying.artworkURL,
    nowPlaying.duration, nowPlaying.isPlaying,
    widgetConfig.theme, widgetConfig.layout, widgetConfig.textColor,
    widgetConfig.backgroundColor, widgetConfig.fontFamily,
  ]);
  if (visible && cardKey === renderedCardKey) {
    lastTimeUpdateAt = 0;
    updateProgress();
    syncProgressLoop();
    return;
  }

  const theme = resolveTheme(widgetConfig);
  const layout = widgetConfig.layout || "Horizontal";
  const dims = layoutDimensions[layout] || layoutDimensions["Horizontal"];
  const duration = nowPlaying.duration || 0;
  const rawProgress = duration > 0 ? (elapsed / duration) * 100 : 0;
  const progress = Number.isFinite(rawProgress)
    ? Math.max(0, Math.min(rawProgress, 100))
    : 0;
  const remaining = duration > 0 ? Math.max(duration - elapsed, 0) : 0;
  // Validated once per build; null means "show the WolfWave fallback mark".
  const artworkHref = safeArtworkURL(nowPlaying.artworkURL);
  // Paused affordance: track stays on stream but artwork dims and a pause
  // glyph overlays the album art. CSS keys off the `.is-paused` root class.
  const isPaused = nowPlaying.isPlaying === false;
  el.classList.toggle("is-paused", isPaused);

  // Container styles. We write theme-driven values inline (the themes are
  // runtime-swappable, so utility classes can't pre-compile them).
  el.style.maxWidth = dims.maxWidth + "px";
  el.style.height = dims.height + "px";
  el.style.background = theme.containerBg;
  el.style.border = theme.containerBorder;
  el.style.boxShadow = theme.containerShadow;
  el.style.borderRadius = theme.containerRadius;
  el.style.backdropFilter = theme.backdropFilter;

  /**
   * Renders the centered pause glyph overlay (two vertical bars on a blurred
   * translucent puck) drawn over the artwork when playback is paused.
   */
  function pauseOverlay(w: number, radius: string): string {
    if (!isPaused) return "";
    const glyph = Math.max(Math.round(w * 0.42), 18);
    return (
      '<div class="pause-overlay" aria-hidden="true" style="position:absolute;inset:0;display:flex;align-items:center;justify-content:center;border-radius:' + radius + ';pointer-events:none;">' +
      '<div class="pause-overlay-bg" style="width:' + glyph + "px;height:" + glyph + 'px;border-radius:9999px;background:rgba(0,0,0,0.55);backdrop-filter:blur(6px);display:flex;align-items:center;justify-content:center;">' +
      '<svg width="' + Math.round(glyph * 0.55) + '" height="' + Math.round(glyph * 0.55) + '" viewBox="0 0 24 24" fill="#FFFFFF">' +
      '<rect x="6" y="5" width="4" height="14" rx="1.2"/>' +
      '<rect x="14" y="5" width="4" height="14" rx="1.2"/>' +
      "</svg>" +
      "</div>" +
      "</div>"
    );
  }

  /**
   * Renders the artwork - either the iTunes Search URL or a WolfWave-branded
   * SVG fallback (wolf mark on brand-blue gradient). Keep the SVG in sync
   * with assets/logo.svg; WolfMark.svg is its native template derivative.
   */
  function artImg(w: number, h: number, radius: string): string {
    const artURL = artworkHref;
    const wrapOpen = '<div class="artwork-wrap" style="position:relative;display:inline-block;width:' + w + "px;height:" + h + 'px;">';
    const wrapClose = pauseOverlay(w, radius) + "</div>";
    if (!artURL) {
      const mark = Math.round(w * 0.52);
      return (
        wrapOpen +
        '<div class="artwork flex items-center justify-center" style="width:' + w + "px;height:" + h + "px;border-radius:" + radius + ";background:linear-gradient(135deg,#0A84FF,#003A78);box-shadow:0 2px 8px rgba(0,0,0,0.3);\">" +
        '<svg width="' + mark + '" height="' + mark + '" viewBox="0 0 15 15" fill="#FFFFFF">' +
        '<g transform="translate(1.65 1.65) scale(.78)"><path d="M11.3 6.08L11.3 5.84C11.3 5.31 11.06 4.81 10.65 4.46L9.16 3.32L9.16 0.58C9.16 0.58 7.8 0.94 7.08 1.86L7.08 0L6.52 0.2C6.45 0.22 4.7 0.86 3.71 3.23L1 4.9L1.88 5.78L0 7.39L0 9.1C0.78 8.33 1.82 7.9 2.92 7.9C3.41 7.9 3.89 7.99 4.33 8.15C4.65 7.23 5.51 5.68 7.5 7.06C9.46 8.42 11.76 9.12 12.82 9.41L12.54 9.74C12.41 9.85 11.69 10.54 10.24 9.76L7.95 8.73L6.67 10.79L7.62 12.07L6.77 13.35L8.01 15L9.58 15L8.3 13.31L9.12 12.08L8.19 10.69C8.23 10.56 8.44 10.25 8.44 10.25L9.2 10.63C11.73 12.13 13.37 10.69 13.43 10.63L15 8.75L11.31 6.08L11.3 6.08ZM9.95 6.42C9.85 6.63 9.6 6.71 9.39 6.61L8.56 6.19C8.35 6.09 8.27 5.84 8.37 5.63C8.47 5.42 8.72 5.34 8.93 5.44L9.76 5.86C9.96 5.96 10.05 6.21 9.95 6.42L9.95 6.42Z"/></g>' +
        '<path d="M.45 6.78v.85M.9 6.2v2M1.35 5.55v3.3M13.65 7.15v3.3M14.1 7.8v2M14.55 8.38v.85" fill="none" stroke="#FFFFFF" stroke-width=".26" stroke-linecap="round"/>' +
        "</svg>" +
        "</div>" +
        wrapClose
      );
    }
    // `artURL` is the parsed `href` of a validated https URL; escape it for the
    // quoted attribute context.
    const safeURL = escapeHtml(artURL);
    const altText = escapeHtml(nowPlaying!.album || nowPlaying!.track || "Album artwork");
    return (
      wrapOpen +
      '<img class="artwork" src="' + safeURL + '" alt="' + altText + '" crossorigin="anonymous" ' +
      'style="width:' + w + "px;height:" + h + "px;border-radius:" + radius + ";object-fit:cover;box-shadow:0 2px 8px rgba(0,0,0,0.3);\">" +
      wrapClose
    );
  }

  const barH = layout === "Vertical" ? "3px" : "4px";
  const timeSize = layout === "Vertical" ? "9px" : "10px";
  const fillStyle =
    "width:100%;background:" + theme.progressFillBg + ";height:100%;border-radius:9999px;transform:scaleX(" + progress / 100 + ");";
  const progressKnob = layout === "Classic"
    ? '<div class="progress-knob" style="left:' + progress + '%"></div>'
    : "";

  // Streams/radio/unknown tracks report duration 0 - an empty bar with
  // "0:00 / -0:00" reads as broken on stream, so omit the row entirely.
  const progressBar = duration <= 0 ? "" :
    '<div class="progress-track" style="background:' + theme.progressTrackBg + ";height:" + barH + ';">' +
    '<div class="progress-fill" style="' + fillStyle + '"></div>' +
    progressKnob +
    "</div>" +
    '<div class="time-row">' +
    '<span class="elapsed-time" style="color:' + theme.textMuted + ";font-family:" + theme.fontFamily + ";font-size:" + timeSize + ';">' + formatTime(elapsed) + "</span>" +
    '<span class="remaining-time" style="color:' + theme.textMuted + ";font-family:" + theme.fontFamily + ";font-size:" + timeSize + ';">-' + formatTime(remaining) + "</span>" +
    "</div>";

  const blurLayer =
    theme.showArtworkBlur && artworkHref
      ? '<div class="blur-layer" style="background-image:' + escapeHtml('url("' + artworkHref + '")') + ';"></div>'
      : "";
  const overlayLayer =
    theme.overlayBg && theme.overlayBg !== "transparent"
      ? '<div class="overlay-layer" style="background:' + theme.overlayBg + ';"></div>'
      : "";
  const noiseLayer = '<div class="noise-layer"></div>';

  let layoutHTML = "";
  if (layout === "Horizontal") {
    const art = hideAlbumArt
      ? ""
      : '<div style="flex-shrink:0;padding:5px;">' + artImg(90, 90, "10px") + "</div>";
    layoutHTML =
      '<div class="flex h-full">' +
      art +
      '<div style="display:flex;flex-direction:column;flex:1;min-width:0;justify-content:center;padding:8px 12px 8px 0;">' +
      '<div class="track-meta" style="min-width:0;">' +
      '<p style="font-size:18px;font-weight:700;line-height:1.2;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;color:' + theme.textPrimary + ";text-shadow:" + theme.textShadow + ";font-family:" + theme.fontFamily + ';">' + escapeHtml(nowPlaying.track) + "</p>" +
      '<p style="font-size:13px;font-style:italic;font-weight:300;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;color:' + theme.textSecondary + ";text-shadow:" + theme.textShadow + ";font-family:" + theme.fontFamily + ';">' + escapeHtml(nowPlaying.artist) + "</p>" +
      "</div>" +
      '<div style="display:flex;align-items:center;margin-top:auto;gap:6px;">' +
      '<div style="flex:1;min-width:0;">' + progressBar + "</div>" +
      "</div>" +
      "</div>" +
      "</div>";
  } else if (layout === "Vertical") {
    const art = hideAlbumArt ? "" : '<div class="shrink-0">' + artImg(200, 200, "10px") + "</div>";
    layoutHTML =
      '<div class="flex flex-col h-full items-center" style="padding:8px;">' +
      art +
      '<div class="track-meta" style="display:flex;flex-direction:column;flex:1;min-width:0;width:100%;align-items:center;justify-content:center;margin-top:4px;">' +
      '<p style="font-size:13px;font-weight:700;text-align:center;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:100%;color:' + theme.textPrimary + ";text-shadow:" + theme.textShadow + ";font-family:" + theme.fontFamily + ';">' + escapeHtml(nowPlaying.track) + "</p>" +
      '<p style="font-size:11px;font-style:italic;font-weight:300;text-align:center;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:100%;color:' + theme.textSecondary + ";text-shadow:" + theme.textShadow + ";font-family:" + theme.fontFamily + ';">' + escapeHtml(nowPlaying.artist) + "</p>" +
      "</div>" +
      '<div style="width:100%;padding:0 4px;margin-top:auto;">' + progressBar + "</div>" +
      "</div>";
  } else if (layout === "Vinyl") {
    // Spinning record: album art is the center label, a circular ring shows
    // progress. The disc spins via CSS (paused by the `.is-paused` root class);
    // there's no linear bar. Unknown durations render the disc with no ring.
    const showRing = duration > 0;
    const label = hideAlbumArt ? "" : artImg(84, 84, "50%");
    // The linear progress bar can take a CSS gradient as `background`, but an SVG
    // stroke cannot - it needs a color or `url(#id)`. Themes like Neon set
    // `progressFillBg` to a gradient, so build a real <linearGradient> when the
    // fill is a gradient and stroke via url(); otherwise stroke the solid color.
    let ringStroke = theme.progressFillBg;
    let ringDefs = "";
    if (/gradient/i.test(ringStroke)) {
      const cols = ringStroke.match(/#[0-9a-fA-F]{3,8}|rgba?\([^)]*\)/g) || ["#FFFFFF"];
      const stops = cols
        .map((c, i) => '<stop offset="' + (cols.length < 2 ? 0 : Math.round((i / (cols.length - 1)) * 100)) + '%" stop-color="' + c + '"></stop>')
        .join("");
      ringDefs = '<defs><linearGradient id="wolfVinylRingGrad" x1="0%" y1="0%" x2="100%" y2="100%">' + stops + "</linearGradient></defs>";
      ringStroke = "url(#wolfVinylRingGrad)";
    }
    const ring = showRing
      ? '<svg class="wolf-vinyl-ring" viewBox="0 0 200 200" aria-hidden="true">' +
        ringDefs +
        '<circle class="wolf-vinyl-ring-track" cx="100" cy="100" r="94" style="stroke:' + theme.progressTrackBg + ';"></circle>' +
        '<circle class="progress-ring" cx="100" cy="100" r="94" style="stroke:' + ringStroke + ';"></circle>' +
        "</svg>"
      : "";
    layoutHTML =
      '<div class="wolf-vinyl" style="display:flex;flex-direction:column;align-items:center;justify-content:center;height:100%;gap:10px;padding:12px;">' +
      '<div class="wolf-vinyl-stage" style="position:relative;width:200px;height:200px;flex-shrink:0;">' +
      '<div class="wolf-vinyl-disc">' +
      '<div class="wolf-vinyl-label">' + label + "</div>" +
      '<div class="wolf-vinyl-spindle"></div>' +
      "</div>" +
      ring +
      "</div>" +
      '<div class="track-meta" style="text-align:center;max-width:100%;min-width:0;">' +
      '<p style="font-size:15px;font-weight:700;line-height:1.2;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;color:' + theme.textPrimary + ";text-shadow:" + theme.textShadow + ";font-family:" + theme.fontFamily + ';">' + escapeHtml(nowPlaying.track) + "</p>" +
      '<p style="font-size:12px;font-style:italic;font-weight:300;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;color:' + theme.textSecondary + ";text-shadow:" + theme.textShadow + ";font-family:" + theme.fontFamily + ';">' + escapeHtml(nowPlaying.artist) + "</p>" +
      "</div>" +
      "</div>";
  } else if (layout === "Classic") {
    // Album tile + a card with title / artist / progress. Same data as
    // Horizontal, re-proportioned with a rounded art tile and progress knob.
    const art = hideAlbumArt
      ? ""
      : '<div style="flex-shrink:0;padding:6px;">' + artImg(92, 92, "14px") + "</div>";
    layoutHTML =
      '<div class="wolf-classic flex h-full items-center">' +
      art +
      '<div style="display:flex;flex-direction:column;flex:1;min-width:0;justify-content:center;padding:8px 14px 8px 4px;">' +
      '<div class="track-meta" style="min-width:0;">' +
      '<p style="font-size:16px;font-weight:700;line-height:1.2;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;color:' + theme.textPrimary + ";text-shadow:" + theme.textShadow + ";font-family:" + theme.fontFamily + ';">' + escapeHtml(nowPlaying.track) + "</p>" +
      '<p style="font-size:13px;font-style:italic;font-weight:300;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;color:' + theme.textSecondary + ";text-shadow:" + theme.textShadow + ";font-family:" + theme.fontFamily + ';">' + escapeHtml(nowPlaying.artist) + "</p>" +
      "</div>" +
      '<div style="margin-top:8px;">' + progressBar + "</div>" +
      "</div>" +
      "</div>";
  } else {
    const art = hideAlbumArt
      ? ""
      : '<div style="flex-shrink:0;padding:5px;">' + artImg(46, 46, "8px") + "</div>";
    layoutHTML =
      '<div class="flex h-full items-center" style="padding:0 4px;">' +
      art +
      '<div class="track-meta" style="flex:1;min-width:0;padding:0 8px;">' +
      '<p style="font-size:13px;font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;color:' + theme.textPrimary + ";text-shadow:" + theme.textShadow + ";font-family:" + theme.fontFamily + ';">' +
      escapeHtml(nowPlaying.track) +
      '<span style="color:' + theme.textMuted + ';"> · </span>' +
      '<span style="color:' + theme.textSecondary + ';">' + escapeHtml(nowPlaying.artist) + "</span>" +
      "</p>" +
      "</div>" +
      "</div>";
  }

  el.innerHTML = blurLayer + overlayLayer + noiseLayer + '<div class="relative h-full">' + layoutHTML + "</div>";
  renderedCardKey = cardKey;

  // Refresh the progress-loop element cache; the rebuild replaced the DOM.
  fillEl = el.querySelector(".progress-fill");
  knobEl = el.querySelector(".progress-knob");
  elapsedTimeEl = el.querySelector(".elapsed-time");
  remainingTimeEl = el.querySelector(".remaining-time");
  lastTimeUpdateAt = Date.now();

  // Vinyl ring: cache the circle and seed its dash values from the current
  // progress so the ring is correct on the first paint (and in the static
  // Settings preview, where the progress timer never runs).
  ringEl = el.querySelector(".progress-ring") as SVGCircleElement | null;
  if (ringEl) {
    const r = Number(ringEl.getAttribute("r")) || 0;
    ringCircumference = 2 * Math.PI * r;
    ringEl.style.strokeDasharray = String(ringCircumference);
    ringEl.style.strokeDashoffset = String(ringCircumference * (1 - progress / 100));
  } else {
    ringCircumference = 0;
  }

  syncProgressLoop();
}

/**
 * Whether the upcoming-queue panel is on: the app's "Show Up Next on Overlay"
 * switch (pushed live in `widget_config`), or the older `?queueTicker=1` link.
 */
function queueTickerOn(): boolean {
  return queueTickerFromURL || widgetConfig.showUpNext === true;
}

/**
 * Renders the opt-in upcoming-queue panel (see `queueTickerOn`). Deliberately
 * independent of `nowPlaying` - unlike `buildWidget`, this must be able to
 * show "queue open" even when nothing is currently playing. Reuses the same
 * `resolveTheme()` preset as the now-playing card so it always matches the
 * active theme with no new design tokens.
 */
function buildQueueTicker(): void {
  const el = document.getElementById("queue-ticker");
  if (!el) return;
  if (!queueTickerOn() || !overlayEnabled || queueUpcoming === null) {
    el.replaceChildren();
    el.classList.add("hidden");
    return;
  }

  const theme = resolveTheme(widgetConfig);
  el.style.background = theme.containerBg;
  el.style.border = theme.containerBorder;
  el.style.borderRadius = theme.containerRadius;
  el.style.backdropFilter = theme.backdropFilter;
  el.style.fontFamily = theme.fontFamily || "";

  if (queueUpcoming.length === 0) {
    el.innerHTML =
      '<p class="queue-ticker-empty" style="color:' + theme.textMuted + ';">Queue open &mdash; !sr to join</p>';
  } else {
    el.innerHTML = queueUpcoming
      .map((item, i) =>
        '<div class="queue-ticker-row">' +
        '<span class="queue-ticker-index" style="color:' + theme.textMuted + ';">' + (i + 1) + "</span>" +
        '<p class="queue-ticker-title" style="color:' + theme.textPrimary + ';">' + escapeHtml(item.title) + "</p>" +
        '<p class="queue-ticker-requester" style="color:' + theme.textSecondary + ';">' + escapeHtml(item.requesterUsername) + "</p>" +
        "</div>"
      )
      .join('<div class="queue-ticker-divider" style="background:' + theme.progressTrackBg + ';"></div>');
  }
  el.classList.remove("hidden");
}

/* ╔════════════════════════════════════════════════════════════════════════╗
 * ║  WEBSOCKET                                                             ║
 * ╚════════════════════════════════════════════════════════════════════════╝
 *
 *  Reconnect: exponential backoff capped at RECONNECT_MAX_MS, with jitter.
 *      delay = min(BASE * 2^(n-1), MAX) * random(0.75 .. 1.25)
 *  Prevents a hammered server from getting hit harder when something is
 *  already wrong, and keeps several browser sources from reconnecting in
 *  lockstep after an app restart.
 */

/** Backoff for attempt `attempt` (1-based), jittered and capped at the ceiling. */
function reconnectDelay(attempt: number): number {
  const base = Math.min(
    RECONNECT_BASE_MS * Math.pow(2, Math.max(attempt, 1) - 1),
    RECONNECT_MAX_MS,
  );
  const jitter =
    RECONNECT_JITTER_MIN +
    Math.random() * (RECONNECT_JITTER_MAX - RECONNECT_JITTER_MIN);
  return Math.min(Math.round(base * jitter), RECONNECT_MAX_MS);
}

/** Schedules the next `connect()` after a jittered exponential backoff. Does not arm the timer while the page is inactive (resume reconnects instead). */
function scheduleReconnect(): void {
  reconnectAttempts++;
  const delay = reconnectDelay(reconnectAttempts);
  console.log("[WolfWave Widget] Disconnected - reconnect in " + delay + "ms (attempt " + reconnectAttempts + ")");
  if (isPageInactive()) return;
  clearReconnectTimer();
  reconnectTimer = window.setTimeout(() => {
    reconnectTimer = null;
    connect();
  }, delay);
}

/** Cancels a pending reconnect. */
function clearReconnectTimer(): void {
  if (reconnectTimer !== null) {
    clearTimeout(reconnectTimer);
    reconnectTimer = null;
  }
}

/** Closes the socket on purpose (page hidden). Handlers are detached first so this never counts as a disconnect or schedules a reconnect. */
function suspendSocket(reason: string): void {
  clearReconnectTimer();
  // Deliberate suspension skips onclose, so discard the old requester list here.
  queueUpcoming = null;
  buildQueueTicker();
  const socket = ws;
  ws = null;
  if (!socket) return;

  // Detach first so a deliberate visibility suspension cannot run the normal
  // disconnect path, clear cached track state, or schedule a reconnect.
  socket.onopen = null;
  socket.onmessage = null;
  socket.onclose = null;
  socket.onerror = null;
  socket.close(1000, reason);
}

/** Mirrors inactive / awaiting-server state onto body classes that CSS uses to pause animation. */
function updateActivityClass(): void {
  document.body.classList.toggle("ww-inactive", isPageInactive());
  document.body.classList.toggle("ww-awaiting-server", awaitingAuthoritativeState);
}

/** While true, cached track state is not painted until the server confirms the current playback snapshot after a reconnect or resume. */
function setAwaitingAuthoritativeState(awaiting: boolean): void {
  awaitingAuthoritativeState = awaiting;
  updateActivityClass();
}

/** Restores painting, autohide, and the progress loop after the page becomes active again. */
function resumeVisibleWork(): void {
  if (isPageInactive() || awaitingAuthoritativeState) return;

  if (visible && hideDeadline !== null && hideDeadline <= Date.now()) {
    autohideExpired = true;
    exitWidget(true);
    return;
  }

  // A transport suspension retains track/config state, but the awaiting gate
  // keeps it unpainted until the server confirms the current playback snapshot.
  if (overlayEnabled && nowPlaying && (visible || pendingEnter)) {
    buildWidget();
  }
  if (pendingEnter && !visible) enterWidget();
  else {
    resumeAutohide();
    syncProgressLoop();
  }
}

/** `visibilitychange` handler: drops the socket while the tab is hidden and reconnects when it returns. */
function handleVisibilityChange(): void {
  updateActivityClass();
  if (document.hidden) {
    stopProgressLoop();
    clearHideTimer(); // Keep the deadline so hidden time still counts.
    setAwaitingAuthoritativeState(true);
    suspendSocket("document hidden");
    return;
  }
  if (pageSuspended) return;
  resumeVisibleWork();
  if (!ws) connect();
}

/** `pagehide` handler: marks the page suspended and drops the socket. */
function handlePageHide(): void {
  pageSuspended = true;
  updateActivityClass();
  stopProgressLoop();
  clearHideTimer();
  setAwaitingAuthoritativeState(true);
  suspendSocket("page hidden");
}

/** `pageshow` handler (e.g. restored from bfcache): resumes work and reconnects. */
function handlePageShow(): void {
  pageSuspended = false;
  updateActivityClass();
  if (document.hidden) return;
  resumeVisibleWork();
  connect();
}

/** Opens the overlay WebSocket, authenticating with the `wolfwave.overlay.<token>` subprotocol. No-op if a socket exists or the page is inactive. */
function connect(): void {
  if (ws || isPageInactive()) return;
  clearReconnectTimer();

  const wsHost = location.hostname || "localhost";
  const wsURL = "ws://" + wsHost + ":" + wsPort;
  console.log("[WolfWave Widget] Connecting to " + wsURL);
  const protocols = wsToken ? ["wolfwave.overlay." + wsToken] : [];
  let socket: WebSocket;
  try {
    socket = new WebSocket(wsURL, protocols);
  } catch (e) {
    // A constructor throw (bad URL, blocked scheme) never fires `onclose`, so
    // without this the widget would stay dead until the page reloads.
    console.warn("[WolfWave Widget] Could not open WebSocket:", e);
    scheduleReconnect();
    return;
  }
  ws = socket;

  socket.onopen = () => {
    if (ws !== socket) return;
    console.log("[WolfWave Widget] Connected to " + wsURL);
    reconnectAttempts = 0;
  };

  socket.onmessage = (event) => {
    if (ws !== socket) return;
    try {
      const msg = parseMessage(event.data);
      if (msg) handleMessage(msg);
    } catch (e) {
      console.warn("[WolfWave Widget] Failed to parse message:", e);
    }
  };

  socket.onclose = () => {
    if (ws !== socket) return;
    ws = null;
    const wasAwaitingState = awaitingAuthoritativeState;
    setAwaitingAuthoritativeState(false);
    nowPlaying = null;
    queueUpcoming = null;
    buildQueueTicker();
    autohideExpired = false;
    hasReceivedTrack = false;
    exitWidget(wasAwaitingState);
    scheduleReconnect();
  };

  socket.onerror = (e) => {
    if (ws === socket) console.warn("[WolfWave Widget] WebSocket error:", e);
  };
}

/* ╔════════════════════════════════════════════════════════════════════════╗
 * ║  MESSAGE HANDLERS                                                      ║
 * ╚════════════════════════════════════════════════════════════════════════╝
 *
 *  One case per server message type. Schemas locked by Swift tests - adding
 *  fields server-side is safe; renaming fields requires a server-coordinated
 *  change. See the `now_playing` / `playback_state` / `progress` payload
 *  builders in `WebSocketServerService.swift`.
 *
 *  Incoming frames are untrusted input: `parseMessage` drops oversized,
 *  non-JSON, and wrongly-shaped frames before any handler sees them.
 */

const isRecord = (v: unknown): v is Record<string, unknown> =>
  typeof v === "object" && v !== null && !Array.isArray(v);
const isFiniteNumber = (v: unknown): v is number =>
  typeof v === "number" && Number.isFinite(v);
const isOptString = (v: unknown): boolean => v === undefined || typeof v === "string";

/**
 * Decode and shape-check one feed frame. Returns null (and the caller ignores
 * it) for anything that is not a known message type with the fields the
 * handlers dereference. Unknown `type`s are dropped, so adding a server-side
 * message never throws here.
 */
function parseMessage(raw: unknown): WSMessage | null {
  if (typeof raw !== "string" || raw.length > MAX_MESSAGE_CHARS) return null;
  let msg: unknown;
  try {
    msg = JSON.parse(raw);
  } catch {
    return null;
  }
  if (!isRecord(msg) || typeof msg.type !== "string") return null;
  const data = msg.data;
  switch (msg.type) {
    case "now_playing":
      if (
        !isRecord(data) ||
        typeof data.track !== "string" ||
        typeof data.artist !== "string" ||
        !isOptString(data.album) ||
        !isFiniteNumber(data.duration) ||
        !isFiniteNumber(data.elapsed) ||
        typeof data.isPlaying !== "boolean" ||
        !(data.artworkURL === undefined || data.artworkURL === null || typeof data.artworkURL === "string")
      ) return null;
      return {
        type: "now_playing",
        data: {
          track: data.track,
          artist: data.artist,
          album: typeof data.album === "string" ? data.album : "",
          duration: data.duration,
          elapsed: data.elapsed,
          isPlaying: data.isPlaying,
          artworkURL: (data.artworkURL as string | null | undefined) ?? null,
        },
      };
    case "progress":
      if (
        !isRecord(data) ||
        !isFiniteNumber(data.elapsed) ||
        !isFiniteNumber(data.duration) ||
        typeof data.isPlaying !== "boolean"
      ) return null;
      return { type: "progress", data: { elapsed: data.elapsed, duration: data.duration, isPlaying: data.isPlaying } };
    case "playback_state":
      if (
        !isRecord(data) ||
        typeof data.isPlaying !== "boolean" ||
        !isOptString(data.track) ||
        !isOptString(data.artist) ||
        !isOptString(data.album)
      ) return null;
      return {
        type: "playback_state",
        data: {
          isPlaying: data.isPlaying,
          track: data.track as string | undefined,
          artist: data.artist as string | undefined,
          album: data.album as string | undefined,
        },
      };
    case "widget_config":
      if (!isRecord(data)) return null;
      {
        // Keep only string-valued known fields; the resolvers call string
        // methods on them.
        const cfg: Partial<WidgetConfig> = {};
        for (const key of ["theme", "layout", "textColor", "backgroundColor", "fontFamily"] as const) {
          if (typeof data[key] === "string") cfg[key] = data[key] as string;
        }
        if (typeof data.showUpNext === "boolean") cfg.showUpNext = data.showUpNext;
        return { type: "widget_config", data: cfg };
      }
    case "overlay_visibility":
      if (!isRecord(data) || typeof data.visible !== "boolean") return null;
      return { type: "overlay_visibility", data: { visible: data.visible } };
    case "queue_upcoming": {
      if (!isRecord(data) || !Array.isArray(data.items)) return null;
      const items: Array<{ title: string; requesterUsername: string }> = [];
      for (const item of data.items.slice(0, 3)) {
        if (!isRecord(item) || typeof item.title !== "string") return null;
        items.push({
          title: item.title,
          requesterUsername: typeof item.requesterUsername === "string" ? item.requesterUsername : "",
        });
      }
      return { type: "queue_upcoming", data: { items } };
    }
    case "welcome":
      return { type: "welcome" };
    default:
      return null;
  }
}

/** Compares by track and artist only; album and artwork changes alone do not count as a new track. */
function isSameTrack(a: NowPlaying | null, b: { track?: string; artist?: string }): boolean {
  if (!a) return false;
  return a.track === b.track && a.artist === b.artist;
}

/** Applies one parsed server frame to widget state; see the file header for the message types. */
function handleMessage(msg: WSMessage): void {
  switch (msg.type) {
    case "now_playing": {
      const data = msg.data;
      const sameTrack = isSameTrack(nowPlaying, data);
      const wasAwaitingState = awaitingAuthoritativeState;

      if (
        wasAwaitingState &&
        sameTrack &&
        visible &&
        hideDeadline !== null &&
        hideDeadline <= Date.now()
      ) {
        setAwaitingAuthoritativeState(false);
        autohideExpired = true;
        exitWidget(true);
        break;
      }

      setAwaitingAuthoritativeState(false);
      nowPlaying = data;
      elapsedRef = { value: data.elapsed, timestamp: Date.now(), isPlaying: data.isPlaying };
      elapsed = data.elapsed;
      hasReceivedTrack = true;
      if (!sameTrack) autohideExpired = false;

      // An autohide is one-shot for the current track. In particular, do not
      // resurrect it when visibility reconnect replays the same now_playing.
      if (autohideExpired && sameTrack) {
        stopProgressLoop();
        break;
      }

      // Keep the freshest track/config in memory while hidden, but avoid DOM
      // rebuilds until OBS can actually paint the result.
      if (!overlayEnabled || isPageInactive()) {
        stopProgressLoop();
        if (overlayEnabled && !visible) pendingEnter = true;
        break;
      }

      if (visible && !sameTrack && !wasAwaitingState) {
        // New track while card is on stream - crossfade inner only.
        swapInner(buildWidget);
      } else {
        buildWidget();
      }

      // Show the card whether the track is playing OR paused - paused tracks
      // still belong on stream with a paused affordance. `exitWidget` only
      // fires from the server-driven "track cleared" path.
      if (!visible) enterWidget();
      else if (!sameTrack) beginAutohideCountdown();
      else if (wasAwaitingState) resumeAutohide();
      syncProgressLoop();
      break;
    }
    case "progress": {
      const data = msg.data;
      const durationChanged = !!nowPlaying && data.duration > 0 && nowPlaying.duration !== data.duration;
      const playbackChanged = !!nowPlaying && nowPlaying.isPlaying !== data.isPlaying;
      // Re-anchor interpolation. Defends against clock drift on long tracks.
      elapsedRef = { value: data.elapsed, timestamp: Date.now(), isPlaying: data.isPlaying };
      elapsed = data.elapsed;
      if (nowPlaying) {
        nowPlaying.elapsed = data.elapsed;
        nowPlaying.isPlaying = data.isPlaying;
        if (data.duration > 0) nowPlaying.duration = data.duration;
        if (
          overlayEnabled &&
          !awaitingAuthoritativeState &&
          !isPageInactive() &&
          (visible || pendingEnter) &&
          (durationChanged || playbackChanged)
        ) {
          buildWidget();
        }
      }
      syncProgressLoop();
      break;
    }
    case "playback_state": {
      const data = msg.data;
      const wasAwaitingState = awaitingAuthoritativeState;
      if (!data.isPlaying) {
        setAwaitingAuthoritativeState(false);
        // This server message means playback fully stopped; pauses arrive as
        // now_playing/progress and retain the track with a paused affordance.
        nowPlaying = null;
        autohideExpired = false;
        elapsedRef = { value: 0, timestamp: Date.now(), isPlaying: false };
        exitWidget(wasAwaitingState);
      } else {
        // A playing-only state is not enough to replace retained DOM after a
        // visibility reconnect. Wait for the following now_playing snapshot.
        if (wasAwaitingState) break;
        // A follow-up now_playing performs the first render after reconnect.
        if (!nowPlaying) break;
        nowPlaying.isPlaying = true;
        if (data.track !== undefined) nowPlaying.track = data.track;
        if (data.artist !== undefined) nowPlaying.artist = data.artist;
        if (data.album !== undefined) nowPlaying.album = data.album;
        elapsedRef = { value: elapsed, timestamp: Date.now(), isPlaying: true };
        if (autohideExpired) {
          stopProgressLoop();
          break;
        }
        if (!overlayEnabled || isPageInactive()) {
          stopProgressLoop();
          if (overlayEnabled && !visible) pendingEnter = true;
          break;
        }
        buildWidget();
        if (!visible) enterWidget();
        syncProgressLoop();
      }
      break;
    }
    case "widget_config": {
      widgetConfig = { ...defaultConfig, ...(msg.data as WidgetConfig) };
      if (
        overlayEnabled &&
        !awaitingAuthoritativeState &&
        !isPageInactive() &&
        nowPlaying &&
        (visible || pendingEnter)
      ) {
        buildWidget();
      }
      buildQueueTicker();
      break;
    }
    case "overlay_visibility": {
      const wasEnabled = overlayEnabled;
      const wasAwaitingState = awaitingAuthoritativeState;
      overlayEnabled = msg.data.visible === true;
      if (overlayEnabled && !wasEnabled) autohideExpired = false;
      if (!overlayEnabled) {
        setAwaitingAuthoritativeState(false);
        exitWidget(wasAwaitingState); // Also removes the pre-connection placeholder.
      } else if (!wasEnabled) {
        // Do not render the locally cached track yet. The server follows this
        // message with an authoritative now_playing replay when a track still
        // exists. Waiting for that frame prevents a track that stopped while
        // cards were hidden from flashing back onto the stream.
        pendingEnter = false;
        stopProgressLoop();
      }
      // The ticker is overlay chrome too: hide/show it in lockstep with the
      // Stream Deck "Hide Overlay" toggle, same as the now-playing card.
      buildQueueTicker();
      break;
    }
    case "queue_upcoming":
      queueUpcoming = msg.data.items;
      buildQueueTicker();
      break;
    case "welcome":
      reconnectAttempts = 0;
      if (!hasReceivedTrack) {
        console.log("[WolfWave Widget] Connected, waiting for music...");
      }
      break;
  }
}

/* ╔════════════════════════════════════════════════════════════════════════╗
 * ║  PREVIEW BRIDGE                                                        ║
 * ╚════════════════════════════════════════════════════════════════════════╝
 *
 *  In-app Settings preview. The native `WidgetAppearancePreview` loads this
 *  exact file in a WKWebView so the preview and the live OBS overlay are the
 *  same renderer (no parallel SwiftUI mock to drift out of sync). There is no
 *  WebSocket in preview mode - the host drives the card directly:
 *
 *    window.WWPreview.track(sampleTrack)   // once, after load
 *    window.WWPreview.config(draftConfig)  // on every appearance edit
 *
 *  Differences from the live path, all deliberate:
 *    • No `connect()` - no socket, no reconnect backoff noise.
 *    • The progress loop never starts, so the card holds a single static frame
 *      instead of advancing/elapsing while the user tweaks settings.
 *    • `#root` gets a checkerboard via the `ww-preview` body class so the
 *      transparent Default theme reads as transparent (matches the stage the
 *      old SwiftUI mock drew).
 */

/** True in the in-app Settings preview (`?preview` or the native host's `__WW_PREVIEW__` flag), where no WebSocket is used. */
function isPreview(): boolean {
  return (
    params.has("preview") ||
    (typeof window !== "undefined" && window.__WW_PREVIEW__ === true)
  );
}

/** Boot path for preview mode: installs `window.WWPreview` so the native host drives the real renderer without a socket. */
function setupPreview(): void {
  document.body.classList.add("ww-preview");

  const el = document.getElementById("widget");
  if (el) {
    // Drop the "Waiting for music…" placeholder and start hidden so the first
    // `track()` plays the entrance once (config edits afterward don't re-bounce).
    el.classList.remove("placeholder");
    el.classList.add("widget-hidden");
  }

  window.WWPreview = {
    config(cfg: Partial<WidgetConfig>): void {
      widgetConfig = { ...defaultConfig, ...cfg };
      if (nowPlaying) buildWidget();
    },
    track(t: Partial<NowPlaying>): void {
      nowPlaying = {
        track: t.track || "",
        artist: t.artist || "",
        album: t.album || "",
        duration: t.duration || 0,
        elapsed: t.elapsed || 0,
        // Keep `isPlaying` truthy so the paused affordance (dimmed art + glyph)
        // never shows in a preview; we just don't run the progress loop.
        isPlaying: t.isPlaying !== false,
        artworkURL: t.artworkURL || null,
      };
      elapsed = nowPlaying.elapsed;
      elapsedRef = { value: elapsed, timestamp: 0, isPlaying: false };
      buildWidget();
      if (!visible) enterWidget();
    },
  };
}

/* ╔════════════════════════════════════════════════════════════════════════╗
 * ║  BOOT                                                                  ║
 * ╚════════════════════════════════════════════════════════════════════════╝ */

// Make sure the container starts in the hidden state so the first enter
// animation has a clean starting frame to transition from.
(function boot() {
  const el = document.getElementById("widget");
  if (el && !el.classList.contains("placeholder")) {
    el.classList.add("widget-hidden");
  }
  if (isPreview()) {
    setupPreview();
    return;
  }
  document.addEventListener("visibilitychange", handleVisibilityChange);
  window.addEventListener("pagehide", handlePageHide);
  window.addEventListener("pageshow", handlePageShow);
  updateActivityClass();
  connect();
})();

export {};
