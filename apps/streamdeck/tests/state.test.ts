import { describe, expect, test } from "bun:test";
import type { InboundFrame } from "../src/wolfwave/protocol.js";
import {
  initialState,
  reduce,
  withPhase,
  type WolfWaveState,
} from "../src/wolfwave/state.js";

/** A live connection with otherwise-default fields. */
const connected: WolfWaveState = { ...initialState, phase: "connected" };

/** Folding inbound frames into the state snapshot. Pure; no client or socket. */
describe("reduce", () => {
  test("welcome marks the connection live and records the version", () => {
    const next = reduce(initialState, {
      kind: "welcome",
      server: "WolfWave",
      version: "2.1.0",
    });
    expect(next.phase).toBe("connected");
    expect(next.serverVersion).toBe("2.1.0");
  });

  test("now_playing folds track metadata", () => {
    const next = reduce(connected, {
      kind: "now_playing",
      data: {
        track: "Howl",
        artist: "Grey Wolf",
        album: "Moonlit",
        duration: 210,
        elapsed: 0,
        isPlaying: true,
        artworkURL: "art",
      },
    });
    expect(next).toMatchObject({
      track: "Howl",
      artist: "Grey Wolf",
      album: "Moonlit",
      isPlaying: true,
      artworkURL: "art",
    });
  });

  test("playback_state keeps artwork only for the same loaded track", () => {
    const playing = reduce(connected, {
      kind: "now_playing",
      data: {
        track: "Howl",
        artist: "Grey Wolf",
        album: "Moonlit",
        duration: 210,
        elapsed: 0,
        isPlaying: true,
        artworkURL: "art",
      },
    });
    const paused = reduce(playing, {
      kind: "playback_state",
      data: {
        isPlaying: false,
        track: "Howl",
        artist: "Grey Wolf",
        album: "Moonlit",
      },
    });
    expect(paused.isPlaying).toBe(false);
    expect(paused.artworkURL).toBe("art");

    for (const data of [
      { track: "", artist: "", album: "" },
      { track: "Howl", artist: "Grey Wolf", album: "Live" },
    ]) {
      const next = reduce(paused, { kind: "playback_state", data: { ...data, isPlaying: false } });
      expect(next.artworkURL).toBe("");
    }
  });

  test("queue_state folds counts and hold state", () => {
    const next = reduce(connected, {
      kind: "queue_state",
      data: { count: 3, pending: 1, held: true, audience: "everyone" },
    });
    expect(next.queueCount).toBe(3);
    expect(next.queuePending).toBe(1);
    expect(next.queueHeld).toBe(true);
  });

  test("hold released elsewhere flips queueHeld back", () => {
    // The app rebroadcasts queue_state on every hold change, including ones made
    // from the tray, chat, or Settings — so the key follows without a press.
    const held = reduce(connected, {
      kind: "queue_state",
      data: { count: 3, pending: 0, held: true, audience: "everyone" },
    });
    const released = reduce(held, {
      kind: "queue_state",
      data: { count: 3, pending: 0, held: false, audience: "everyone" },
    });
    expect(released.queueHeld).toBe(false);
  });

  test("health folds every flag", () => {
    const next = reduce(connected, {
      kind: "health",
      data: { music: true, twitch: false, discord: true, discordState: "connected", overlay: false },
    });
    expect(next.health).toEqual({
      music: true,
      twitch: false,
      discordState: "connected",
      discord: true,
      overlay: false,
    });
  });

  test("a protocol ack moves the plugin to outdated", () => {
    const next = reduce(connected, {
      kind: "ack",
      action: "skip",
      ok: false,
      error: "protocol",
    });
    expect(next.phase).toBe("outdated");
  });

  test("other acks leave state untouched", () => {
    for (const frame of [
      { kind: "ack", action: "skip", ok: true },
      { kind: "ack", action: "approve_next", ok: false, error: "empty" },
      { kind: "ack", action: "approve_next", ok: false, error: "full" },
    ] satisfies InboundFrame[]) {
      expect(reduce(connected, frame)).toBe(connected);
    }
  });
});

/** An unchanged fold must return the same object so subscribers can skip repaints. */
describe("reference stability", () => {
  test("an unchanged fold returns the same object", () => {
    // This is what stops an unchanged `now_playing` re-emit from
    // repainting every visible key.
    const state = reduce(connected, {
      kind: "queue_state",
      data: { count: 2, pending: 0, held: false, audience: "everyone" },
    });
    const again = reduce(state, {
      kind: "queue_state",
      data: { count: 2, pending: 0, held: false, audience: "everyone" },
    });
    expect(again).toBe(state);
  });

  test("unknown frames are inert", () => {
    expect(reduce(connected, { kind: "unknown", type: "progress" })).toBe(
      connected,
    );
  });

  test("progress does not repaint ordinary keys", () => {
    expect(reduce(connected, { kind: "progress", data: { elapsed: 12, duration: 180, isPlaying: true } })).toBe(connected);
  });

  test("an unchanged health payload does not allocate", () => {
    const state = reduce(connected, {
      kind: "health",
      data: { music: true, twitch: true, discord: false, discordState: "off", overlay: true },
    });
    const again = reduce(state, {
      kind: "health",
      data: { music: true, twitch: true, discord: false, discordState: "off", overlay: true },
    });
    expect(again).toBe(state);
  });
});

/** Phase transitions and which of them discard the track snapshot. */
describe("withPhase", () => {
  test("is a no-op for the current phase", () => {
    expect(withPhase(connected, "connected")).toBe(connected);
  });

  test("dropping to disconnected clears the stale snapshot", () => {
    const live = reduce(connected, {
      kind: "now_playing",
      data: {
        track: "Howl",
        artist: "Grey Wolf",
        album: "Moonlit",
        duration: 1,
        elapsed: 0,
        isPlaying: true,
        artworkURL: "art",
      },
    });
    const dropped = withPhase(live, "disconnected");
    // Keeping "Howl" on a key after WolfWave quits would read as live.
    expect(dropped.track).toBe("");
    expect(dropped.isPlaying).toBe(false);
    expect(dropped.phase).toBe("disconnected");
  });

  test("unauthorized also clears", () => {
    expect(withPhase(connected, "unauthorized")).toMatchObject({
      phase: "unauthorized",
      track: "",
    });
  });

  test("outdated preserves the snapshot", () => {
    // The socket is still live here — only the command channel is unusable.
    const live = { ...connected, track: "Howl" };
    expect(withPhase(live, "outdated")).toMatchObject({
      phase: "outdated",
      track: "Howl",
    });
  });
});

/** The outdated verdict is about the app version, so it outlives one socket. */
describe("outdated across reconnects", () => {
  const welcome = (version: string): InboundFrame => ({ kind: "welcome", server: "WolfWave", version });
  const protocolAck: InboundFrame = { kind: "ack", action: "skip", ok: false, error: "protocol" };

  test("survives a reconnect to the same WolfWave version", () => {
    let s = reduce(initialState, welcome("2.1.0"));
    s = reduce(s, protocolAck);
    s = withPhase(s, "disconnected");
    expect(s.phase).toBe("disconnected");
    expect(s.track).toBe("");
    s = reduce(s, welcome("2.1.0"));
    expect(s.phase).toBe("outdated");
  });

  test("updating WolfWave clears it", () => {
    let s = reduce(initialState, welcome("2.1.0"));
    s = reduce(s, protocolAck);
    s = withPhase(s, "disconnected");
    s = reduce(s, welcome("2.2.0"));
    expect(s.phase).toBe("connected");
    expect(s.outdatedVersion).toBe("");
  });

  test("a protocol ack before any welcome is not sticky", () => {
    let s = reduce(initialState, protocolAck);
    expect(s.phase).toBe("outdated");
    s = withPhase(s, "disconnected");
    s = reduce(s, welcome("2.1.0"));
    expect(s.phase).toBe("connected");
  });
});
