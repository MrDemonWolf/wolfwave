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
  ban,
  check,
  countKeyImage,
  hold,
  keyImage,
  labelKeyImage,
  play,
  trash,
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

  test("a two-word label stacks at a larger size than a long single word", () => {
    const stacked = keyImage({ glyph: ban, label: "BLOCK SONG" });
    expect(textNodes(stacked)).toEqual(["BLOCK", "SONG"]);
    expect(fontSize(stacked)).toBeGreaterThan(
      fontSize(keyImage({ glyph: ban, label: "ANNOUNCE" })),
    );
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

  test("shrinks the type past two characters so it stays on the key", () => {
    const two = labelKeyImage({ glyph: check, label: "ALL" });
    const short = labelKeyImage({ glyph: check, label: "ON" });
    expect(fontSize(short)).toBeGreaterThan(fontSize(two));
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
