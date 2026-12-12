import { describe, expect, test } from "bun:test";
import { connectionStatus } from "../src/connection-status.js";
import { initialState } from "../src/wolfwave/state.js";

/**
 * Covers the phase relayed to the Property Inspector. Pure, so no socket or
 * Stream Deck runtime is involved.
 */
describe("connectionStatus", () => {
  test("a refused handshake while disconnected reads as rejected", () => {
    expect(connectionStatus(initialState, "rejected")).toEqual({
      type: "connection",
      phase: "rejected",
    });
  });

  // Something answered that is not WolfWave, so the panel can point at the port.
  test("a non-WolfWave answer while disconnected reads as unexpected", () => {
    expect(connectionStatus(initialState, "unexpected")).toEqual({
      type: "connection",
      phase: "unexpected",
    });
  });

  test("a plain disconnect stays disconnected", () => {
    expect(connectionStatus(initialState, null).phase).toBe("disconnected");
  });

  // A stale failure must not override a socket that is actually up.
  test("a live connection is never reported as a failure", () => {
    const live = { ...initialState, phase: "connected" as const };
    expect(connectionStatus(live, "rejected").phase).toBe("connected");
    expect(connectionStatus(live, "unexpected").phase).toBe("connected");
  });
});
