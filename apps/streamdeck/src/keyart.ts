/**
 * Every pixel the plugin draws, in one place.
 *
 * Two consumers share these definitions so the art can never drift:
 * `scripts/generate-icons.ts` bakes the static manifest images at build time,
 * and the actions in `src/actions/` compose live art at runtime via
 * `KeyAction.setImage()`, which accepts a raw SVG string.
 *
 * Design rules, all of them about reading a 72x72 key from across a room:
 *
 * - **On is a tile, not a colored glyph.** A brand-filled key with the glyph
 *   drawn in navy reads at a glance; a blue glyph on a dark key does not.
 * - **Color is the second channel.** Destructive keys are red, "needs you" is
 *   amber, live is brand cyan, everything else is white on navy.
 * - **Numbers are the hero on counting keys.** A queue depth rendered as a big
 *   numeral beats the same digit squeezed into the Elgato title strip.
 */

/** Key images are authored at 72x72; Stream Deck scales for @2x displays. */
export const KEY_SIZE = 72;
/** Elgato's required size for the action-list icon. */
const ACTION_ICON_SIZE = 20;

export const Palette = {
  /** WolfWave navy gives every idle key an intentional, branded surface. */
  surface: "#091533",
  /** Recessed caption rail shared by every standard action key. */
  rail: "#102A52",
  /** Active tile. Navy ink on cyan stays legible and unmistakably WolfWave. */
  tile: "#0FACED",
  navy: "#091533",
  white: "#FFFFFF",
  /** Unavailable, not merely off. */
  dim: "#73859F",
  danger: "#D92D42",
  warning: "#F5A524",
} as const;

/**
 * Glyphs are authored on a 24x24 grid and stroked, so one definition serves the
 * 20px action icon and the 72px key without redrawing. `weight` scales stroke
 * widths: strokes tuned for a 20px icon read thin blown up to key size.
 */
export type Glyph = (color: string, weight?: number) => string;

const stroke = (d: string, color: string, width: number) =>
  `<path d="${d}" fill="none" stroke="${color}" stroke-width="${round(width)}" stroke-linecap="round" stroke-linejoin="round"/>`;
const solid = (d: string, color: string) => `<path d="${d}" fill="${color}"/>`;

export const play: Glyph = (c) => solid("M8.5 5.8 18.6 12 8.5 18.2Z", c);
export const pause: Glyph = (c) =>
  solid("M8 5.8h3v12.4H8Z", c) + solid("M13 5.8h3v12.4h-3Z", c);
export const skip: Glyph = (c, w = 1) =>
  solid("M5.8 5.8 14.4 12 5.8 18.2Z", c) + stroke("M17.4 5.8v12.4", c, 2.6 * w);
export const check: Glyph = (c, w = 1) =>
  stroke("M4.6 12.4 9.8 17.6 19.4 6.6", c, 2.6 * w);
export const trash: Glyph = (c, w = 1) =>
  stroke("M4 6.8h16", c, 2.1 * w) +
  stroke("M9.2 6.8V4.6h5.6v2.2", c, 2.1 * w) +
  stroke("M6.2 7.4 7.3 19.6h9.4l1.1-12.2", c, 2.1 * w) +
  stroke("M10.4 10.4v5.8M13.6 10.4v5.8", c, 1.7 * w);
export const ban: Glyph = (c, w = 1) =>
  `<circle cx="12" cy="12" r="8" fill="none" stroke="${c}" stroke-width="${round(2.2 * w)}"/>` +
  stroke("M6.3 6.3 17.7 17.7", c, 2.2 * w);
export const monitor: Glyph = (c, w = 1) =>
  `<rect x="2.8" y="4.4" width="18.4" height="12.8" rx="2.2" fill="none" stroke="${c}" stroke-width="${round(2.2 * w)}"/>` +
  stroke("M8.6 20.4h6.8", c, 2.2 * w);
/** A pair of beamed notes. The fallback when album art can't be fetched. */
export const note: Glyph = (c, w = 1) =>
  stroke("M10 16.8V5.2l8.4-1.6v11.2", c, 2.2 * w) +
  `<ellipse cx="7.4" cy="17" rx="2.8" ry="2.4" fill="${c}"/>` +
  `<ellipse cx="15.8" cy="14.8" rx="2.8" ry="2.4" fill="${c}"/>`;
export const clock: Glyph = (c, w = 1) =>
  `<circle cx="12" cy="12" r="8" fill="none" stroke="${c}" stroke-width="${round(2 * w)}"/>` +
  stroke("M12 6.8v5.6l3.6 2.2", c, 2 * w);

/**
 * Speech bubble with one eighth note in it: say what's playing.
 *
 * The note ignores `weight`. It sits inside another shape, so thickening it for
 * key size fills the gaps that make it a note and leaves a blob.
 */
export const announce: Glyph = (c, w = 1) =>
  `<path d="M2.8 6A2.6 2.6 0 0 1 5.4 3.4h13.2A2.6 2.6 0 0 1 21.2 6v8.6a2.6 2.6 0 0 1-2.6 2.6H10l-4.6 3.6v-3.6A2.6 2.6 0 0 1 2.8 14.6Z" fill="none" stroke="${c}" stroke-width="${round(1.8 * w)}" stroke-linejoin="round"/>` +
  stroke("M12.6 12.8V6.6l3 2", c, 1.6) +
  `<ellipse cx="11" cy="12.9" rx="2.2" ry="1.7" fill="${c}"/>`;

/**
 * A person struck through: block the requester, not the song.
 *
 * The slash crosses the whole figure rather than tucking into a corner. A short
 * stroke beside the shoulder reads as part of the body, not as a negation.
 */
export const personBlock: Glyph = (c, w = 1) =>
  `<circle cx="11" cy="7.4" r="3.5" fill="none" stroke="${c}" stroke-width="${round(2.1 * w)}"/>` +
  stroke("M4.6 20c0-3.6 2.9-6.2 6.4-6.2s6.4 2.6 6.4 6.2", c, 2.1 * w) +
  stroke("M3.4 21 20.6 3.8", c, 2.5 * w);

/** A person with a chevron: who is allowed to request, cycling tighter. */
export const audienceGate: Glyph = (c, w = 1) =>
  `<circle cx="9.4" cy="7.4" r="3.4" fill="none" stroke="${c}" stroke-width="${round(2.1 * w)}"/>` +
  stroke("M3 19.8c0-3.7 2.9-6.1 6.4-6.1 1.3 0 2.5.3 3.5.9", c, 2.1 * w) +
  stroke("M16 10.6 20.4 15 16 19.4", c, 2.2 * w);

/**
 * The queue keys draw a list, not bare transport bars. Hold used to reuse the
 * pause glyph, which put an identical pair of bars on two keys that do very
 * different things — one pauses Apple Music, the other stops the request queue.
 */
const queueLines = (c: string, w: number) =>
  stroke("M3 6.4h18", c, 2.2 * w) +
  stroke("M3 12h10.5", c, 2.2 * w) +
  stroke("M3 17.6h10.5", c, 2.2 * w);
export const hold: Glyph = (c, w = 1) =>
  queueLines(c, w) + solid("M16 10.6h2.1v10.4H16Z", c) + solid("M19.4 10.6h2.1v10.4h-2.1Z", c);
export const resume: Glyph = (c, w = 1) =>
  queueLines(c, w) + solid("M16 10.4 22.8 15.8 16 21.2Z", c);
/**
 * Queue list with an X: this request goes, the queue carries on.
 *
 * The lower lines are shorter than `queueLines` on purpose: the X needs its own
 * column, clear of both of them at key weight.
 */
export const rejectRequest: Glyph = (c, w = 1) =>
  stroke("M3 6.4h18", c, 2.2 * w) +
  stroke("M3 12h6.4", c, 2.2 * w) +
  stroke("M3 17.6h6.4", c, 2.2 * w) +
  stroke("M14.8 13.2 21.2 19.6M21.2 13.2l-6.4 6.4", c, 2.4 * w);

// MARK: - Composers

interface KeyArtOptions {
  glyph: Glyph;
  /**
   * Fills the whole key. The glyph uses contrasting navy ink on top of it, which
   * is the "this is on / this is live" treatment.
   */
  tile?: string;
  /** Glyph color when there is no tile. Defaults to white. */
  tint?: string;
  /**
   * Short action word baked into the key for recognition on the device. A space
   * splits it over two lines ("BLOCK SONG"), which keeps the type readable.
   */
  label?: string;
  /**
   * Set when the key carries an Elgato title. Lifts the glyph clear of the
   * bottom title strip instead of letting the two collide.
   */
  titled?: boolean;
}

/** A plain key: optional tile, one glyph. */
export function keyImage({ glyph, tile, tint, label, titled }: KeyArtOptions): string {
  const active = tile === Palette.tile;
  const warning = tile === Palette.warning;
  const danger = tint === Palette.danger;
  const unavailable = tint === Palette.dim;
  const words = label?.split(" ") ?? [];
  const stacked = words.length > 1;
  const box = stacked ? 36 : titled && !label ? 40 : 44;
  const centerY = stacked ? 20 : label ? 25 : titled ? 30 : KEY_SIZE / 2;
  const ink = active ? Palette.navy : warning ? Palette.warning : (tint ?? Palette.white);
  const rail = active
    ? Palette.navy
    : warning
      ? Palette.warning
      : danger
        ? Palette.danger
        : Palette.rail;
  const labelInk = active
    ? Palette.tile
    : warning
      ? Palette.navy
      : danger
        ? Palette.white
        : unavailable
          ? Palette.dim
          : Palette.white;
  return svg(
    KEY_SIZE,
    field(active ? Palette.tile : Palette.surface) +
      place(glyph(ink, 1.35), box, centerY) +
      (stacked
        ? band(rail, 40, 32) +
          words
            .map((word, line) => text(escapeText(word), KEY_SIZE / 2, 53 + line * 13, 12, labelInk))
            .join("")
        : label
        ? band(rail, 50, 22) +
          text(
            escapeText(label),
            KEY_SIZE / 2,
            65,
            label.length > 6 ? 8 : label.length > 4 ? 9 : 10,
            labelInk,
          )
        : ""),
  );
}

/**
 * A key whose whole point is a number: small glyph up top, then the action word
 * and the count rendered large underneath. The word stays because a bare "7"
 * under a small trash can doesn't say what pressing it does. A count of zero
 * degrades to the plain key rather than shouting "0" at the streamer.
 */
export function countKeyImage(
  options: KeyArtOptions & { count: number },
): string {
  const { glyph, label, count } = options;
  if (count <= 0) return keyImage(options);
  const { field: surface, ink, rail, railInk } = keyColors(options);
  return svg(
    KEY_SIZE,
    field(surface) +
      place(glyph(ink, 1.15), 24, 15) +
      band(rail, 30, 42) +
      (label ? text(escapeText(label), KEY_SIZE / 2, 42, 10, railInk) : "") +
      text(count > 99 ? "99+" : String(count), KEY_SIZE / 2, 65, 24, railInk),
  );
}

/**
 * Glyph on top, short word underneath, both baked into the image.
 *
 * The word goes in the art rather than the Elgato title for the same reason the
 * counts do: the title strip is the streamer's to label the key with, and it
 * renders in whatever font and size they picked.
 */
export function labelKeyImage(
  options: KeyArtOptions & { label: string },
): string {
  const { glyph, label } = options;
  const { field: surface, ink, rail, railInk } = keyColors(options);
  return svg(
    KEY_SIZE,
    field(surface) +
      place(glyph(ink, 1.15), 30, 22) +
      band(rail, 50, 22) +
      text(label, KEY_SIZE / 2, 65, label.length > 2 ? 9 : 10, railInk),
  );
}

/** Surface, glyph, and rail colors shared by the count and word keys. */
function keyColors({ tile, tint }: Pick<KeyArtOptions, "tile" | "tint">) {
  const active = tile === Palette.tile;
  const warning = tile === Palette.warning;
  const danger = tint === Palette.danger;
  const ink = active ? Palette.navy : warning ? Palette.warning : (tint ?? Palette.white);
  return {
    field: active ? Palette.tile : Palette.surface,
    ink,
    rail: active ? Palette.navy : warning ? Palette.warning : danger ? Palette.danger : Palette.rail,
    railInk: active ? Palette.tile : warning ? Palette.navy : danger ? Palette.white : ink,
  };
}

/**
 * A key showing album art with the track scrolling across the bottom.
 *
 * The art is an `<image>` carrying its own data URI, because `setImage` takes
 * one image and this key needs art *and* text. The text band is a solid strip
 * rather than a gradient: it has to stay readable over whatever the cover art
 * happens to be, including a white one.
 *
 * `offset` and `cycle` come from `marquee.ts`; the string is drawn twice, one
 * cycle apart, so the tail is followed straight by the head.
 */
export function nowPlayingImage(options: {
  art?: string;
  label: string;
  offset?: number;
  paused?: boolean;
}): string {
  const { art, label, offset = 0, paused = false } = options;
  const size = KEY_SIZE;
  const bandHeight = 22;
  const bandY = size - bandHeight;
  const fontSize = 14;
  const baseline = size - 7;

  // SVG 1.2 Tiny only. The Stream Deck app is Qt, and QtSvg implements Tiny --
  // no nested `<svg>`, no `<clipPath>`, no filters. Anything richer makes the
  // renderer drop the whole image, leaving the key on its previous art, which
  // is indistinguishable from the plugin not running. Clipping the marquee is
  // therefore done in JS (`visibleSlice`) rather than asked of the renderer.
  const background = art
    ? `<image xlink:href="${escapeText(art)}" x="0" y="0" width="${size}" height="${size}"/>`
    : field("#101014") + place(note(Palette.white, 1.1), 30, 22);

  return [
    `<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink"`,
    ` width="${size}" height="${size}" viewBox="0 0 ${size} ${size}">`,
    background,
    paused ? `<rect x="51" y="4" width="17" height="17" rx="3" fill="#000000"/><path d="M56 8h2.5v9H56zm5 0h2.5v9H61z" fill="#FFFFFF"/>` : "",
    `<rect x="0" y="${round(bandY)}" width="${size}" height="${bandHeight}" fill="#000000"/>`,
    `<text x="${round(offset)}" y="${round(baseline)}" fill="#FFFFFF"`,
    ` font-family="Helvetica" font-size="${fontSize}" font-weight="bold">${escapeText(label)}</text>`,
    `</svg>`,
  ].join("");
}

/** A dedicated, legible timer with a small progress bar. */
export function trackTimeImage(elapsed: number, duration: number, remaining: boolean, paused = false): string {
  const valid = Number.isFinite(elapsed) && Number.isFinite(duration) && duration > 0 && elapsed >= 0;
  const position = valid ? Math.min(elapsed, duration) : 0;
  const seconds = valid ? Math.floor(remaining ? duration - position : position) : 0;
  const minutes = Math.floor(seconds / 60);
  const time = valid ? `${remaining ? "−" : ""}${minutes}:${String(seconds % 60).padStart(2, "0")}` : "--:--";
  return svg(KEY_SIZE,
    field(Palette.surface) +
    (valid && paused ? text("PAUSED", 36, 14, 8, Palette.white) : "") +
    text(time, 36, 35, time.length > 6 ? 15 : 20, Palette.white) +
    text(remaining ? "LEFT" : "ELAPSED", 36, 51, 8, Palette.white) +
    `<rect x="6" y="59" width="60" height="5" rx="2.5" fill="${Palette.rail}"/>` +
    (valid ? `<rect x="6" y="59" width="${round(60 * position / duration)}" height="5" rx="2.5" fill="${Palette.tile}"/>` : ""));
}

/** Connection feedback replaces live art and leaves the user-title area clear. */
export function connectionStatusImage(label: string): string {
  return svg(KEY_SIZE,
    field(Palette.surface) +
    `<circle cx="36" cy="17" r="4" fill="${Palette.dim}"/>` +
    text(escapeText(label), 36, 40, 12, Palette.white));
}

/**
 * Track titles are arbitrary text off the internet and land inside an SVG
 * document, so the five XML metacharacters have to go. An unescaped `&` alone
 * makes the whole image unparseable and the key renders blank.
 */
export function escapeText(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&apos;");
}

/** The action-list icon: monochrome white, no background, per Elgato's spec. */
export function actionIcon(glyph: Glyph): string {
  const scale = (ACTION_ICON_SIZE - 2) / 24;
  return svg(
    ACTION_ICON_SIZE,
    `<g transform="translate(1 1) scale(${round(scale, 4)})">${glyph(Palette.white, 1)}</g>`,
  );
}

// MARK: - Private helpers

function svg(size: number, body: string): string {
  return (
    `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 ${size} ${size}">` +
    body +
    `</svg>`
  );
}

/** A solid field over the entire key. The key's own corner rounding clips it. */
function field(color: string): string {
  return `<rect width="${KEY_SIZE}" height="${KEY_SIZE}" fill="${color}"/>`;
}

/** A solid control-label rail. Solid fills are reliable in Qt's SVG Tiny renderer. */
function band(color: string, y: number, height: number): string {
  return `<rect y="${y}" width="${KEY_SIZE}" height="${height}" fill="${color}"/>`;
}

/** Places a 24-grid glyph in a `box`-wide square centred at (36, centerY). */
function place(body: string, box: number, centerY: number): string {
  const scale = box / 24;
  const x = (KEY_SIZE - box) / 2;
  const y = centerY - box / 2;
  return `<g transform="translate(${round(x)} ${round(y)}) scale(${round(scale, 4)})">${body}</g>`;
}

function text(
  value: string,
  x: number,
  baseline: number,
  size: number,
  color: string,
): string {
  return (
    `<text x="${round(x)}" y="${round(baseline)}" fill="${color}" font-family="Helvetica Neue, Helvetica, Arial, sans-serif"` +
    ` font-size="${round(size)}" font-weight="700" text-anchor="middle">${value}</text>`
  );
}

/** Keeps generated SVG byte-stable so the CI drift check stays meaningful. */
function round(value: number, places = 2): string {
  return String(Number(value.toFixed(places)));
}
