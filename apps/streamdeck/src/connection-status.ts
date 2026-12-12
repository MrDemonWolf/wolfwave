/**
 * What the Property Inspector is told about the connection.
 *
 * The panel can only validate the token's *shape*. Whether WolfWave accepted it
 * is known only here, so the plugin relays it. Kept apart from `plugin.ts`
 * (which connects at import time) so it can be unit tested.
 */

import type { HandshakeFailure } from "./wolfwave/client.js";
import type { WolfWaveState } from "./wolfwave/state.js";

/** Message sent to the Property Inspector via `sendToPropertyInspector`. */
export type ConnectionStatus = {
  type: "connection";
  /**
   * `rejected` and `unexpected` are a `disconnected` socket that reached
   * something: WolfWave refusing the token, or a listener that is not WolfWave
   * (usually the wrong port).
   */
  phase:
    | "connected"
    | "disconnected"
    | "unauthorized"
    | "outdated"
    | HandshakeFailure;
};

/**
 * Builds the message for the Property Inspector.
 *
 * @param handshakeFailure - Why the last attempt failed when something
 *   answered. Only reported while disconnected; a live connection always
 *   reports its phase.
 */
export function connectionStatus(
  state: WolfWaveState,
  handshakeFailure: HandshakeFailure | null,
): ConnectionStatus {
  if (state.phase === "disconnected" && handshakeFailure) {
    return { type: "connection", phase: handshakeFailure };
  }
  return { type: "connection", phase: state.phase };
}
