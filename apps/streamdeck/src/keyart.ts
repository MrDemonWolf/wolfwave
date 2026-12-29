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
 * Glyphs are authored on a 24x24 grid, so one definition serves the 20px action
 * icon and the 72px key without redrawing.
 *
 * One family, four rules:
 *
 * - **One stroke.** Every outline is `STROKE` wide with round caps and joins.
 *   `weight` scales it: 1 for the 20px action icon, `KEY_WEIGHT` on a key.
 * - **One live area.** Art stays inside 3..21 on both axes, so every glyph
 *   lands the same optical size whichever key it sits on.
 * - **Solids are soft.** Filled shapes carry a thin same-color stroke, which
 *   rounds their corners to match the stroked ones.
 * - **Details don't thicken.** A mark that sits inside another shape (the note
 *   in the bubble, the bars in the trash) ignores `weight`; thickened, it
 *   closes the gaps that make it legible.
 */
export type Glyph = (color: string, weight?: number) => string;

/** The family's stroke width in grid units. */
const STROKE = 2;
/** Heavier verbs: the check, the X, a transport bar. Still one value. */
const BOLD = 2.6;
/** Stroke multiplier for glyphs drawn on a key. */
const KEY_WEIGHT = 1.3;

const stroke = (d: string, color: string, width: number) =>
  `<path d="${d}" fill="none" stroke="${color}" stroke-width="${round(width)}" stroke-linecap="round" stroke-linejoin="round"/>`;
const solid = (d: string, color: string) =>
  `<path d="${d}" fill="${color}" stroke="${color}" stroke-width="1.2" stroke-linejoin="round"/>`;
const ring = (cx: number, cy: number, r: number, color: string, width: number) =>
  `<circle cx="${cx}" cy="${cy}" r="${r}" fill="none" stroke="${color}" stroke-width="${round(width)}"/>`;
const dot = (cx: number, cy: number, rx: number, ry: number, color: string) =>
  `<ellipse cx="${cx}" cy="${cy}" rx="${rx}" ry="${ry}" fill="${color}"/>`;

// MARK: Transport

export const play: Glyph = (c) => solid("M8.2 5.8 18.6 12 8.2 18.2Z", c);
export const pause: Glyph = (c) => stroke("M8.6 6.6v10.8M15.4 6.6v10.8", c, 3.6);
export const skip: Glyph = (c, w = 1) =>
  solid("M5.4 6.2 14.2 12 5.4 17.8Z", c) + stroke("M18.4 6.2v11.6", c, BOLD * w);
/** A pair of beamed notes. The fallback when album art can't be fetched. */
export const note: Glyph = (c, w = 1) =>
  stroke("M9.6 16.6V6l8.8-1.8v10.6", c, STROKE * w) +
  dot(7, 16.8, 2.9, 2.5, c) +
  dot(15.8, 15, 2.9, 2.5, c);
export const clock: Glyph = (c, w = 1) =>
  ring(12, 12, 8, c, STROKE * w) + stroke("M12 7.4V12l3.2 2", c, STROKE * w);

// MARK: Queue

/**
 * The queue keys share a short list on the left and give the right half to the
 * verb, drawn as tall as the list. The verb used to be a badge tucked under a
 * long first line, and at count-key size a pair of bars and a triangle that
 * small were the same smudge.
 *
 * The list also keeps Hold apart from Play / Pause: one pauses Apple Music, the
 * other stops the request queue.
 */
const queueList = (c: string, w: number) =>
  stroke("M3.4 6.6h6.4M3.4 12h6.4M3.4 17.4h6.4", c, STROKE * w);
export const hold: Glyph = (c, w = 1) =>
  queueList(c, w) + stroke("M14.6 6.8v10.4M19.8 6.8v10.4", c, 3);
export const resume: Glyph = (c, w = 1) =>
  queueList(c, w) + solid("M13.8 6.4 21.2 12 13.8 17.6Z", c);
/** Queue list with an X: this request goes, the queue carries on. */
export const rejectRequest: Glyph = (c, w = 1) =>
  queueList(c, w) + stroke("M14 8 21 16M21 8l-7 8", c, BOLD * w);
export const check: Glyph = (c, w = 1) =>
  stroke("M4.6 12.6 9.6 17.6 19.4 6.6", c, BOLD * w);
export const trash: Glyph = (c, w = 1) =>
  stroke("M4.4 7h15.2", c, STROKE * w) +
  stroke("M9.4 6.8V4.4h5.2v2.4", c, STROKE * w) +
  stroke("M6.4 7.4 7.4 19.6h9.2l1-12.2", c, STROKE * w) +
  stroke("M10.4 11v5M13.6 11v5", c, 1.5);

// MARK: Blocking

/**
 * The "no" sign as a corner badge. Both block keys draw their subject whole and
 * put this beside it. A slash across the subject turned a person into a tangle
 * of three strokes.
 */
const blockBadge = (c: string, w: number) =>
  ring(17, 16.4, 4.4, c, STROKE * w) + stroke("M13.9 13.3 20.1 19.5", c, STROKE * w);
/** One eighth note with the block badge: bar this song. */
export const blockSong: Glyph = (c, w = 1) =>
  stroke("M9.8 15.4V4.2c2.6.5 5 1.8 5.8 4.6", c, STROKE * w) +
  dot(7, 16, 3, 2.6, c) +
  blockBadge(c, w);
/** A person with the block badge: bar the requester, not the song. */
export const personBlock: Glyph = (c, w = 1) =>
  ring(9, 7.6, 3.4, c, STROKE * w) +
  stroke("M3.2 19.6c0-3.5 2.6-5.9 5.8-5.9.4 0 .8 0 1.2.1", c, STROKE * w) +
  blockBadge(c, w);

// MARK: Stream

/**
 * A screen with a now-playing chip on it (cover and title): the overlay is showing. The hidden
 * state is the same screen with nothing on it, so the pair is a picture of what
 * viewers see. No stand: this is the stream, not a monitor on a desk.
 */
const screen = (c: string, w: number) =>
  `<rect x="3" y="5" width="18" height="14" rx="2.6" fill="none" stroke="${c}" stroke-width="${round(STROKE * w)}"/>`;
export const overlay: Glyph = (c, w = 1) =>
  screen(c, w) +
  `<rect x="6.4" y="12.2" width="3.6" height="3.6" rx="0.9" fill="${c}"/>` +
  stroke("M12.6 14h4.2", c, 2);
export const overlayHidden: Glyph = (c, w = 1) => screen(c, w);
/** Speech bubble with one eighth note in it: say what's playing. */
export const announce: Glyph = (c, w = 1) =>
  stroke(
    "M5.6 4h12.8A2.6 2.6 0 0 1 21 6.6v7.8a2.6 2.6 0 0 1-2.6 2.6H11l-4.6 3.6V17h-.8A2.6 2.6 0 0 1 3 14.4V6.6A2.6 2.6 0 0 1 5.6 4Z",
    c,
    STROKE * w,
  ) +
  stroke("M12.8 12.4V7l3 1.8", c, 1.6) +
  dot(11.2, 12.5, 2.1, 1.7, c);

// MARK: Audience

/** Two people: anyone can request. Also the action-list icon for the key. */
export const everyone: Glyph = (c, w = 1) =>
  ring(8.8, 8, 3.3, c, STROKE * w) +
  stroke("M3 19.4c0-3.4 2.6-5.6 5.8-5.6s5.8 2.2 5.8 5.6", c, STROKE * w) +
  stroke("M15.4 4.9a3.3 3.3 0 0 1 0 6.2", c, STROKE * w) +
  stroke("M17.6 14.2c2 .8 3.4 2.6 3.4 5.2", c, STROKE * w);
/** A star: subscribers. */
export const subscribers: Glyph = (c, w = 1) =>
  stroke(starPath(12, 12.6, 8.8, 4.1), c, STROKE * w);
/** A cut gem: VIPs (and subscribers). */
export const vips: Glyph = (c, w = 1) =>
  stroke("M7.6 4.6h8.8l4.4 5.4L12 20.2 3.2 10Z", c, STROKE * w) +
  stroke("M3.6 10h16.8", c, STROKE * w);
/** A shield: moderators only. */
export const moderators: Glyph = (c, w = 1) =>
  stroke("M12 3.6 19 6v5.4c0 4.4-2.9 7.6-7 9-4.1-1.4-7-4.6-7-9V6Z", c, STROKE * w) +
  stroke("M9 11.8l2.2 2.2 3.8-4.2", c, 1.7);

/**
 * One glyph per audience, keyed by the word the key shows. The tiers used to
 * share one person-and-chevron drawing, so SUB, VIP and MOD differed only by a
 * 9px word.
 */
const AUDIENCE_GLYPHS: Record<string, Glyph> = {
  ALL: everyone,
  SUB: subscribers,
  VIP: vips,
  MOD: moderators,
};

// MARK: Connection

/**
 * A chain link pulled apart, with a tick either side of the break: nothing is
 * connected. Drawn level and turned 45 degrees, the way a link is usually seen.
 */
export const unlinked: Glyph = (c, w = 1) =>
  `<g transform="rotate(-45 12 12)">` +
  stroke("M8.2 8.2H6.6a3.8 3.8 0 0 0 0 7.6h1.6", c, STROKE * w) +
  stroke("M15.8 8.2h1.6a3.8 3.8 0 0 1 0 7.6h-1.6", c, STROKE * w) +
  stroke("M12 4.6v2.6M12 16.8v2.6", c, STROKE * w) +
  `</g>`;
/** A key: the control token needs attention. */
export const token: Glyph = (c, w = 1) =>
  ring(7.6, 12, 4, c, STROKE * w) +
  stroke("M11.8 12H21M17.2 12v3.6M20.8 12v2.8", c, STROKE * w);
/** A turning arrow: WolfWave and the plugin need to match versions. */
export const update: Glyph = (c, w = 1) =>
  stroke("M19 12a7 7 0 1 1-2.05-4.95", c, STROKE * w) +
  stroke("M17.6 3.2v4.4H13.2", c, STROKE * w);

/** A five-point star as one closed path, point up. */
function starPath(cx: number, cy: number, outer: number, inner: number): string {
  const points: string[] = [];
  for (let i = 0; i < 10; i += 1) {
    const radius = i % 2 === 0 ? outer : inner;
    const angle = (Math.PI / 5) * i - Math.PI / 2;
    points.push(`${round(cx + radius * Math.cos(angle))} ${round(cy + radius * Math.sin(angle))}`);
  }
  return `M${points.join("L")}Z`;
}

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

/**
 * The grid every key shares. A key is a glyph zone over a label rail; only the
 * height of the rail changes with what it has to carry.
 *
 * All action words are one size. They used to run from 8 to 12px depending on
 * how long the word was, which made neighbouring keys look unrelated.
 */
const LABEL_SIZE = 10;
/** Rail under a one-word label. */
const RAIL = { y: 50, height: 22, baseline: 64.5 } as const;
/** Rail under a two-word label. */
const STACKED_RAIL = { y: 42, height: 30, baselines: [54, 66] } as const;
/** Rail under a word and a large value: the count keys and Request Audience. */
const HERO_RAIL = { y: 30, height: 42, word: 42.5, value: 65.5 } as const;

/** A plain key: optional tile, one glyph. */
export function keyImage(options: KeyArtOptions): string {
  const { glyph, label, titled } = options;
  const { field: surface, ink, rail, railInk } = keyColors(options);
  const words = label?.split(" ") ?? [];
  const stacked = words.length > 1;
  const box = stacked ? 34 : label ? 40 : titled ? 38 : 44;
  const centerY = stacked ? 21 : label ? 25 : titled ? 28 : KEY_SIZE / 2;
  return svg(
    KEY_SIZE,
    field(surface) +
      place(glyph(ink, KEY_WEIGHT), box, centerY) +
      (stacked
        ? band(rail, STACKED_RAIL.y, STACKED_RAIL.height) +
          words
            .map((word, line) =>
              text(escapeText(word), KEY_SIZE / 2, STACKED_RAIL.baselines[line] ?? 66, LABEL_SIZE, railInk),
            )
            .join("")
        : label
          ? band(rail, RAIL.y, RAIL.height) +
            text(escapeText(label), KEY_SIZE / 2, RAIL.baseline, LABEL_SIZE, railInk)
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
      place(glyph(ink, KEY_WEIGHT), 24, 15) +
      band(rail, HERO_RAIL.y, HERO_RAIL.height) +
      (label ? text(escapeText(label), KEY_SIZE / 2, HERO_RAIL.word, LABEL_SIZE, railInk) : "") +
      text(count > 99 ? "99+" : String(count), KEY_SIZE / 2, HERO_RAIL.value, 24, railInk),
  );
}

/**
 * Glyph on top, a short word large underneath, both baked into the image.
 *
 * The word is the value of the key (who can request), so it gets the weight a
 * count gets rather than the size of an action label. It goes in the art rather
 * than the Elgato title because the title strip is the streamer's to label the
 * key with, and it renders in whatever font and size they picked.
 *
 * `step` draws a row of pips under the word with that many lit: the key cycles,
 * and the pips say how far round it is.
 */
export function labelKeyImage(
  options: KeyArtOptions & { label: string; step?: { at: number; of: number } },
): string {
  const { glyph, label, step } = options;
  const { field: surface, ink, rail, railInk } = keyColors(options);
  const size = label.length > 3 ? 13 : 18;
  return svg(
    KEY_SIZE,
    field(surface) +
      place(glyph(ink, KEY_WEIGHT), 26, 16) +
      band(rail, HERO_RAIL.y, HERO_RAIL.height) +
      text(escapeText(label), KEY_SIZE / 2, step ? 51 : 57, size, railInk) +
      (step ? pips(step.at, step.of, railInk, surface === Palette.tile ? "#0B4A78" : "#3A5580") : ""),
  );
}

/**
 * The Request Audience key: a glyph of its own per audience, the audience word,
 * and one pip per step of the cycle. `step` counts from 1 (everyone).
 */
export function audienceKeyImage(label: string, step: number, steps: number): string {
  return labelKeyImage({
    glyph: AUDIENCE_GLYPHS[label] ?? everyone,
    label,
    // Open is the resting state; anything narrower is a gate the streamer put
    // up on purpose and should be able to see at a glance.
    tile: step > 1 ? Palette.tile : undefined,
    step: { at: step, of: steps },
  });
}

/** A centred row of pips, `at` of them lit. */
function pips(at: number, of: number, lit: string, unlit: string): string {
  const width = 9;
  const gap = 3;
  const left = (KEY_SIZE - (of * width + (of - 1) * gap)) / 2;
  let row = "";
  for (let i = 0; i < of; i += 1) {
    row += `<rect x="${round(left + i * (width + gap))}" y="60" width="${width}" height="4" rx="2" fill="${i < at ? lit : unlit}"/>`;
  }
  return row;
}

/** Surface, glyph, and rail colors shared by every composed key. */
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
 * happens to be, including a white one. It is the same navy rail every other
 * key ends in, so the one key that is mostly somebody else's artwork still
 * belongs to the set.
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
  const fontSize = 14;
  const baseline = size - 6.5;

  // SVG 1.2 Tiny only. The Stream Deck app is Qt, and QtSvg implements Tiny --
  // no nested `<svg>`, no `<clipPath>`, no filters. Anything richer makes the
  // renderer drop the whole image, leaving the key on its previous art, which
  // is indistinguishable from the plugin not running. Clipping the marquee is
  // therefore done in JS (`visibleSlice`) rather than asked of the renderer.
  const background = art
    ? `<image xlink:href="${escapeText(art)}" x="0" y="0" width="${size}" height="${size}"/>`
    : field(Palette.surface) + place(note(Palette.white, KEY_WEIGHT), 34, 25);

  return [
    `<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink"`,
    ` width="${size}" height="${size}" viewBox="0 0 ${size} ${size}">`,
    background,
    paused ? `<rect x="50" y="4" width="18" height="18" rx="4" fill="${Palette.navy}"/><path d="M56 8h2.5v9H56zm5 0h2.5v9H61z" fill="#FFFFFF"/>` : "",
    `<rect x="0" y="${RAIL.y}" width="${size}" height="${RAIL.height}" fill="${Palette.navy}"/>`,
    `<text x="${round(offset)}" y="${round(baseline)}" fill="#FFFFFF"`,
    ` font-family="Helvetica" font-size="${fontSize}" font-weight="bold">${escapeText(label)}</text>`,
    `</svg>`,
  ].join("");
}

/**
 * A dedicated, legible timer: the time large, a progress bar, and a rail word
 * saying which time it is. Paused greys the time and the bar and the rail says
 * so; a leading minus still tells remaining from elapsed.
 */
export function trackTimeImage(elapsed: number, duration: number, remaining: boolean, paused = false): string {
  const valid = Number.isFinite(elapsed) && Number.isFinite(duration) && duration > 0 && elapsed >= 0;
  const position = valid ? Math.min(elapsed, duration) : 0;
  const seconds = valid ? Math.floor(remaining ? duration - position : position) : 0;
  const minutes = Math.floor(seconds / 60);
  const time = valid ? `${remaining ? "−" : ""}${minutes}:${String(seconds % 60).padStart(2, "0")}` : "--:--";
  const frozen = valid && paused;
  const ink = !valid || frozen ? Palette.dim : Palette.white;
  return svg(KEY_SIZE,
    field(Palette.surface) +
    text(time, 36, 29, time.length > 6 ? 16 : time.length > 5 ? 19 : 22, ink) +
    `<rect x="7" y="37" width="58" height="5" rx="2.5" fill="${Palette.rail}"/>` +
    (valid ? `<rect x="7" y="37" width="${round(Math.max(5, 58 * position / duration))}" height="5" rx="2.5" fill="${frozen ? Palette.dim : Palette.tile}"/>` : "") +
    band(Palette.rail, RAIL.y, RAIL.height) +
    text(frozen ? "PAUSED" : remaining ? "LEFT" : "ELAPSED", 36, RAIL.baseline, LABEL_SIZE, Palette.white));
}

/**
 * Connection feedback replaces live art. Each problem gets its own glyph and
 * color: grey for "nothing to talk to", amber for the two the streamer has to
 * fix. Three identical grey dots over three words told them apart by reading
 * only.
 *
 * Everything sits in the top two thirds, which leaves the title area clear so
 * a user-set label cannot cover the word.
 */
const CONNECTION_ART: Record<string, { glyph: Glyph; color: string }> = {
  Offline: { glyph: unlinked, color: Palette.dim },
  "Token?": { glyph: token, color: Palette.warning },
  Update: { glyph: update, color: Palette.warning },
};
export function connectionStatusImage(label: string): string {
  const art = CONNECTION_ART[label];
  return svg(KEY_SIZE,
    field(Palette.surface) +
    (art
      ? place(art.glyph(art.color, KEY_WEIGHT), 30, 19)
      : `<circle cx="36" cy="19" r="4" fill="${Palette.dim}"/>`) +
    text(escapeText(label), 36, 49, 12, art?.color === Palette.warning ? Palette.warning : Palette.white));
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
