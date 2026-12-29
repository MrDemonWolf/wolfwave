/**
 * Key art is pure string building, so it is testable without a device. What
 * matters here is what a streamer can actually see: the count, which dots are
 * lit, and whether the "on" treatment is the tile rather than a tinted glyph.
 */

import { describe, expect, test } from "bun:test";
import {
  KEY_SIZE,
  Palette,
  actionIcon,
  announce,
  audienceKeyImage,
  blockSong,
  check,
  clock,
  connectionStatusImage,
  countKeyImage,
  everyone,
  hold,
  keyImage,
  labelKeyImage,
  moderators,
  note,
  nowPlayingImage,
  overlay,
  overlayHidden,
  pause,
  personBlock,
  play,
  rejectRequest,
  resume,
  skip,
  subscribers,
  token,
  trackTimeImage,
  trash,
  unlinked,
  update,
  vips,
  type Glyph,
} from "../src/keyart.js";

/** The count is rendered as text; everything else in the key is paths/circles. */
function textNodes(svg: string): string[] {
  return [...svg.matchAll(/<text[^>]*>([^<]*)<\/text>/g)].map((m) => m[1] ?? "");
}

function isSingleRootSvg(svg: string): boolean {
  return (
    svg.startsWith("<svg ") &&
    svg.endsWith("</svg>") &&
    svg.indexOf("<svg", 1) === -1
  );
}

describe("keyImage", () => {
  test("is a single-root SVG at key size", () => {
    const svg = keyImage({ glyph: play });
    expect(isSingleRootSvg(svg)).toBe(true);
    expect(svg).toContain(`width="${KEY_SIZE}" height="${KEY_SIZE}"`);
  });

  test("an on state fills the whole key and uses navy ink", () => {
    const svg = keyImage({ glyph: hold, tile: Palette.tile });
    expect(svg).toContain(
      `<rect width="${KEY_SIZE}" height="${KEY_SIZE}" fill="${Palette.tile}"`,
    );
    expect(svg).toContain(Palette.navy);
  });

  test("an off state paints the WolfWave navy surface", () => {
    expect(keyImage({ glyph: hold })).toContain(`fill="${Palette.surface}"`);
  });

  test("tint colours the glyph when there is no tile", () => {
    expect(keyImage({ glyph: trash, tint: Palette.danger })).toContain(
      Palette.danger,
    );
  });

  test("a titled key lifts the glyph clear of the title strip", () => {
    const titled = keyImage({ glyph: play, titled: true });
    const plain = keyImage({ glyph: play });
    expect(titled).not.toBe(plain);
    // Same glyph, smaller box placed higher up.
    expect(offsetY(titled)).toBeLessThan(offsetY(plain));
  });

  test("bakes a short action label into the key", () => {
    expect(textNodes(keyImage({ glyph: play, label: "PLAY" }))).toEqual(["PLAY"]);
  });

  test("a two-word label stacks over two lines", () => {
    expect(textNodes(keyImage({ glyph: blockSong, label: "BLOCK SONG" }))).toEqual([
      "BLOCK",
      "SONG",
    ]);
  });

  test("every action word is one size, however long it is", () => {
    const sizes = ["PLAY", "NEXT", "ANNOUNCE", "OVERLAY", "BLOCK SONG", "BLOCK USER"].flatMap(
      (label) => fontSizes(keyImage({ glyph: play, label })),
    );
    sizes.push(...fontSizes(countKeyImage({ glyph: trash, label: "CLEAR", count: 7 })).slice(0, 1));
    expect(new Set(sizes).size).toBe(1);
  });

  test("the longest label fits the key at that size", () => {
    // Helvetica bold caps average about 0.72em; ANNOUNCE is the widest word.
    const size = fontSize(keyImage({ glyph: announce, label: "ANNOUNCE" }));
    expect("ANNOUNCE".length * size * 0.72).toBeLessThan(KEY_SIZE - 8);
  });
});

describe("countKeyImage", () => {
  test("renders the count", () => {
    expect(textNodes(countKeyImage({ glyph: hold, count: 7 }))).toEqual(["7"]);
  });

  test("keeps the action word beside the count", () => {
    expect(
      textNodes(countKeyImage({ glyph: trash, label: "CLEAR", count: 7 })),
    ).toEqual(["CLEAR", "7"]);
  });

  test("caps at 99+ so the numeral never overruns the key", () => {
    expect(textNodes(countKeyImage({ glyph: hold, count: 250 }))).toEqual([
      "99+",
    ]);
  });

  test("an empty queue degrades to the plain key rather than showing 0", () => {
    expect(countKeyImage({ glyph: hold, count: 0 })).toBe(
      keyImage({ glyph: hold }),
    );
  });

  test("a negative count cannot happen but must not print one", () => {
    expect(textNodes(countKeyImage({ glyph: check, count: -1 }))).toEqual([]);
  });

  test("the count uses dark ink on a warning tile", () => {
    const svg = countKeyImage({
      glyph: check,
      count: 3,
      tile: Palette.warning,
      tint: Palette.dim,
    });
    expect(svg).toContain(`fill="${Palette.warning}"`);
    expect(svg).toContain(`fill="${Palette.navy}"`);
    expect(svg).not.toContain(Palette.dim);
  });

  test("destructive counts use white text on the red rail", () => {
    const svg = countKeyImage({ glyph: trash, count: 99, tint: Palette.danger });
    expect(svg).toContain(`height="42" fill="${Palette.danger}"`);
    expect(svg).toMatch(new RegExp(`<text[^>]+fill="${Palette.white}"[^>]*>99</text>`));
  });
});

describe("labelKeyImage", () => {
  test("bakes the word into the art, not the Elgato title", () => {
    expect(textNodes(labelKeyImage({ glyph: check, label: "SUB" }))).toEqual([
      "SUB",
    ]);
  });

  test("shrinks the type past three characters so it stays on the key", () => {
    const long = labelKeyImage({ glyph: check, label: "MODS" });
    const short = labelKeyImage({ glyph: check, label: "ALL" });
    expect(fontSize(short)).toBeGreaterThan(fontSize(long));
  });

  test("sets the word larger than an action label, because it is the value", () => {
    expect(fontSize(labelKeyImage({ glyph: check, label: "SUB" }))).toBeGreaterThan(
      fontSize(keyImage({ glyph: check, label: "APPROVE" })),
    );
  });

  test("draws one pip per step and lights the ones reached", () => {
    const svg = labelKeyImage({ glyph: check, label: "VIP", step: { at: 3, of: 4 } });
    const pips = [...svg.matchAll(/<rect x="[\d.]+" y="60"[^>]*fill="([^"]+)"/g)].map((m) => m[1]);
    expect(pips.length).toBe(4);
    expect(pips.filter((fill) => fill === Palette.white).length).toBe(3);
    expect(labelKeyImage({ glyph: check, label: "VIP" })).not.toContain('y="60"');
  });
});

describe("audienceKeyImage", () => {
  const keys = ["ALL", "SUB", "VIP", "MOD"].map((label, index) =>
    audienceKeyImage(label, index + 1, 4),
  );

  test("shows the audience word", () => {
    expect(keys.map((svg) => textNodes(svg))).toEqual([["ALL"], ["SUB"], ["VIP"], ["MOD"]]);
  });

  test("gives every audience its own glyph, not one drawing and a word", () => {
    const glyphs = keys.map((svg) => glyphBody(svg).replaceAll(Palette.navy, Palette.white));
    expect(new Set(glyphs).size).toBe(4);
  });

  test("everyone rests on navy and anything narrower is tiled", () => {
    const tiled = `<rect width="${KEY_SIZE}" height="${KEY_SIZE}" fill="${Palette.tile}"`;
    expect(keys[0]).not.toContain(tiled);
    for (const svg of keys.slice(1)) expect(svg).toContain(tiled);
  });

  test("an audience this build has never heard of still draws a key", () => {
    expect(textNodes(audienceKeyImage("NEW", 1, 4))).toEqual(["NEW"]);
  });
});

describe("connectionStatusImage", () => {
  const offline = connectionStatusImage("Offline");
  const badToken = connectionStatusImage("Token?");
  const outdated = connectionStatusImage("Update");

  test("says what is wrong in words", () => {
    expect(textNodes(offline)).toEqual(["Offline"]);
    expect(textNodes(badToken)).toEqual(["Token?"]);
    expect(textNodes(outdated)).toEqual(["Update"]);
  });

  test("gives each problem its own glyph", () => {
    const glyphs = [offline, badToken, outdated].map((svg) =>
      glyphBody(svg).replaceAll(Palette.warning, Palette.dim),
    );
    expect(new Set(glyphs).size).toBe(3);
  });

  test("offline is grey; the two the streamer must fix are amber", () => {
    expect(offline).toContain(Palette.dim);
    expect(offline).not.toContain(Palette.warning);
    expect(badToken).toContain(Palette.warning);
    expect(outdated).toContain(Palette.warning);
  });

  test("keeps the word out of the title area at the bottom of the key", () => {
    for (const svg of [offline, badToken, outdated]) {
      expect(Number(svg.match(/<text x="[\d.]+" y="([\d.]+)"/)?.[1])).toBeLessThan(52);
    }
  });

  test("an unknown status still draws rather than throwing", () => {
    expect(textNodes(connectionStatusImage("Other"))).toEqual(["Other"]);
  });
});

describe("the glyph family", () => {
  const glyphs: Record<string, Glyph> = {
    play, pause, skip, note, clock, hold, resume, rejectRequest, check, trash,
    blockSong, personBlock, overlay, overlayHidden, announce, everyone,
    subscribers, vips, moderators, unlinked, token, update,
  };

  test("every glyph is distinct", () => {
    const bodies = Object.values(glyphs).map((glyph) => glyph("#FFFFFF", 1));
    expect(new Set(bodies).size).toBe(bodies.length);
  });

  test("hold and resume differ by more than the list they share", () => {
    expect(hold("#FFFFFF")).not.toBe(resume("#FFFFFF"));
    // Resume's verb is a filled triangle; hold's is stroked bars.
    expect(resume("#FFFFFF")).toContain('fill="#FFFFFF"');
    expect(hold("#FFFFFF")).not.toContain('fill="#FFFFFF"');
  });

  test("the overlay key draws the chip only while the overlay is showing", () => {
    expect(overlay("#FFFFFF").startsWith(overlayHidden("#FFFFFF"))).toBe(true);
    expect(overlay("#FFFFFF").length).toBeGreaterThan(overlayHidden("#FFFFFF").length);
  });

  test("every glyph takes its color from the caller and nothing else", () => {
    for (const [name, glyph] of Object.entries(glyphs)) {
      const colors = new Set(
        [...glyph("#123456", 1).matchAll(/(?:fill|stroke)="([^"]+)"/g)].map((m) => m[1]),
      );
      colors.delete("none");
      expect([name, [...colors]]).toEqual([name, ["#123456"]]);
    }
  });

  test("outline strokes share one width at a given weight", () => {
    // Two widths at most per glyph family: the outline and the heavier verb.
    const widths = new Set<number>();
    for (const glyph of [clock, trash, everyone, vips, token, update, unlinked, personBlock]) {
      const all = [...glyph("#FFFFFF", 1).matchAll(/stroke-width="([\d.]+)"/g)].map((m) => Number(m[1]));
      widths.add(Math.max(...all));
    }
    expect([...widths]).toEqual([2]);
  });

  test("stays inside what Qt's SVG Tiny renderer can draw", () => {
    const everything = [
      ...Object.values(glyphs).map((glyph) => keyImage({ glyph, label: "WORD" })),
      audienceKeyImage("SUB", 2, 4),
      connectionStatusImage("Offline"),
      trackTimeImage(65, 180, false),
      nowPlayingImage({ label: "Song" }),
    ];
    for (const svg of everything) {
      expect(isSingleRootSvg(svg)).toBe(true);
      expect(svg).not.toMatch(/<(clipPath|filter|mask|style|linearGradient|radialGradient|defs)\b/);
      expect(svg).not.toMatch(/\b(class|style)="/);
    }
  });
});

describe("trackTimeImage", () => {
  test("names the time it shows on the rail", () => {
    expect(textNodes(trackTimeImage(65, 180, false))).toEqual(["1:05", "ELAPSED"]);
    expect(textNodes(trackTimeImage(65, 180, true))).toEqual(["−1:55", "LEFT"]);
  });

  test("paused greys the time and says so", () => {
    const svg = trackTimeImage(65, 180, false, true);
    expect(textNodes(svg)).toEqual(["1:05", "PAUSED"]);
    expect(svg).toContain(Palette.dim);
    expect(svg).not.toContain(Palette.tile);
  });

  test("the rail word matches every other key's label size", () => {
    expect(fontSizes(trackTimeImage(65, 180, false)).at(-1)).toBe(
      fontSize(keyImage({ glyph: play, label: "PLAY" })),
    );
  });
});

describe("nowPlayingImage", () => {
  test("falls back to the note glyph on the navy surface without artwork", () => {
    const svg = nowPlayingImage({ label: "Song" });
    expect(svg).toContain(`fill="${Palette.surface}"`);
    expect(svg).not.toContain("<image");
  });
});

describe("actionIcon", () => {
  test("is monochrome white at 20px, per Elgato's action-list spec", () => {
    const svg = actionIcon(check);
    expect(isSingleRootSvg(svg)).toBe(true);
    expect(svg).toContain('width="20" height="20"');
    expect(svg).toContain(Palette.white);
    expect(svg).not.toContain("<rect");
    for (const color of [Palette.tile, Palette.danger, Palette.warning]) {
      expect(svg).not.toContain(color);
    }
  });

  test("no action icon paints a background", () => {
    for (const glyph of [play, skip, hold, check, trash, blockSong, announce, rejectRequest, personBlock, everyone, note, clock]) {
      expect(actionIcon(glyph)).not.toMatch(/<rect (?:width|y=)/);
    }
  });
});

/** The rendered font-size of the key's baked-in text. */
function fontSize(svg: string): number {
  const match = svg.match(/font-size="([\d.]+)"/);
  return match ? Number(match[1]) : Number.NaN;
}

/** The y translate of the glyph group, i.e. how far down the key it sits. */
function offsetY(svg: string): number {
  const match = svg.match(/translate\(([\d.]+) ([\d.]+)\)/);
  return match ? Number(match[2]) : Number.NaN;
}

/** Every font-size in the key, in document order. */
function fontSizes(svg: string): number[] {
  return [...svg.matchAll(/font-size="([\d.]+)"/g)].map((m) => Number(m[1]));
}

/** The contents of the key's glyph group. */
function glyphBody(svg: string): string {
  return svg.match(/<g transform="translate[^"]*">(.*?)<\/g>(?=<rect|<text)/)?.[1] ?? "";
}
