import { describe, expect, test } from "bun:test";
import { parseConnectLink } from "../src/deep-link.js";

const TOKEN = "a1".repeat(32);

describe("parseConnectLink", () => {
  test("reads the token and port WolfWave sends", () => {
    expect(parseConnectLink({ path: "/connect", fragment: `token=${TOKEN}&port=8765` })).toEqual({
      token: TOKEN,
      port: 8765,
    });
    expect(parseConnectLink({ path: "/connect/", fragment: `port=9000&token=${TOKEN}` })?.port).toBe(9000);
  });

  test("ignores other links and malformed credentials", () => {
    const bad: [string, string][] = [
      ["/", `token=${TOKEN}&port=8765`],
      ["/connected", `token=${TOKEN}&port=8765`],
      ["/connect", ""],
      ["/connect", `token=${TOKEN}`],
      ["/connect", `token=${TOKEN.slice(1)}&port=8765`],
      ["/connect", `token=${"z".repeat(64)}&port=8765`],
      ["/connect", `token=${TOKEN}&port=0`],
      ["/connect", `token=${TOKEN}&port=65536`],
      ["/connect", `token=${TOKEN}&port=-1`],
      ["/connect", `token=${TOKEN}&port=87e2`],
    ];
    for (const [path, fragment] of bad) expect(parseConnectLink({ path, fragment })).toBeNull();
  });
});
