/**
 * The plugin's view of WolfWave, folded from inbound frames.
 *
 * Kept as a pure reducer so key rendering is a function of state and every
 * transition is unit testable without a socket. The client owns an instance and
 * re-renders keys whenever `reduce` returns a changed object.
 */

import type {
  AckFrame,
  HealthData,
  InboundFrame,
  PlaybackStateData,
  RequestAudience,
} from "./protocol.js";
import { isProtocolMismatch } from "./protocol.js";

/** How the plugin should render keys right now. */
export type ConnectionPhase =
  /** No socket, or actively retrying. Keys show the disconnected state. */
  | "disconnected"
  /** Socket open and authenticated. */
  | "connected"
  /**
   * Token is not 64 hex characters, so retrying will not help. A blank token
   * stops the client instead, which reads as `disconnected` (Offline).
   */
  | "unauthorized"
  /** WolfWave rejected our protocol version. Keys show the update state. */
  | "outdated";

export interface WolfWaveState {
  phase: ConnectionPhase;
  /** App version from the `welcome` frame, empty until connected. */
  serverVersion: string;
  /**
   * The WolfWave version that rejected our protocol, empty when none has.
   * Kept across reconnects so the same app does not look healthy again after a
   * restart or a dropped socket; a `welcome` from any other version clears it.
   */
  outdatedVersion: string;
  track: string;
  artist: string;
  album: string;
  isPlaying: boolean;
  artworkURL: string;
  queueCount: number;
  queuePending: number;
  /** Authoritative hold state from `queue_state`, not a local guess. */
  queueHeld: boolean;
  /** Who may request right now. Authoritative, same as `queueHeld`. */
  requestAudience: RequestAudience;
  health: HealthData;
}

export const initialState: WolfWaveState = {
  phase: "disconnected",
  serverVersion: "",
  outdatedVersion: "",
  track: "",
  artist: "",
  album: "",
  isPlaying: false,
  artworkURL: "",
  queueCount: 0,
  queuePending: 0,
  queueHeld: false,
  requestAudience: "everyone",
  health: { music: false, twitch: false, discord: false, discordState: "off", overlay: false },
};

/** A lightweight playback update can reuse artwork and timing only for the same loaded track. */
export function sameTrack(state: WolfWaveState, data: PlaybackStateData): boolean {
  return data.track !== "" && data.track === state.track && data.artist === state.artist && data.album === state.album;
}

/**
 * Folds an inbound frame into state.
 *
 * Returns the *same object reference* when nothing changed, so callers can use
 * an identity check to skip a key re-render. Progress has its own subscriber
 * path so its timer cannot repaint unrelated keys.
 */
export function reduce(
  state: WolfWaveState,
  frame: InboundFrame,
): WolfWaveState {
  switch (frame.kind) {
    case "welcome": {
      // Same version string means the same protocol, so a version that already
      // rejected us still will. A different version (an update) gets a fresh try.
      const stillOutdated =
        state.outdatedVersion !== "" && state.outdatedVersion === frame.version;
      return changed(state, {
        phase: stillOutdated ? "outdated" : "connected",
        serverVersion: frame.version,
        outdatedVersion: stillOutdated ? state.outdatedVersion : "",
      });
    }

    case "now_playing":
      return changed(state, {
        track: frame.data.track,
        artist: frame.data.artist,
        album: frame.data.album,
        isPlaying: frame.data.isPlaying,
        artworkURL: frame.data.artworkURL,
      });

    case "playback_state":
      return changed(state, {
        track: frame.data.track,
        artist: frame.data.artist,
        album: frame.data.album,
        isPlaying: frame.data.isPlaying,
        artworkURL: sameTrack(state, frame.data) ? state.artworkURL : "",
      });

    case "queue_state":
      return changed(state, {
        queueCount: frame.data.count,
        queuePending: frame.data.pending,
        queueHeld: frame.data.held,
        requestAudience: frame.data.audience,
      });

    case "health":
      return healthChanged(state, frame.data)
        ? { ...state, health: frame.data }
        : state;

    case "ack":
      // A protocol rejection is the one ack that changes how keys render; every
      // other outcome is per-key feedback the action handles itself.
      return isProtocolMismatch(frame)
        ? changed(state, { phase: "outdated", outdatedVersion: state.serverVersion })
        : state;

    case "progress":
    case "unknown":
      return state;
  }
}

/** Applies a socket-level transition that no frame carries. */
export function withPhase(
  state: WolfWaveState,
  phase: ConnectionPhase,
): WolfWaveState {
  if (state.phase === phase) return state;
  // Dropping the connection invalidates the snapshot: keeping the last track on
  // screen after WolfWave quits would show stale info as if it were live. The
  // protocol verdict survives, so a reconnect to the same version stays outdated.
  if (phase === "disconnected" || phase === "unauthorized") {
    return { ...initialState, phase, outdatedVersion: state.outdatedVersion };
  }
  return { ...state, phase };
}

// MARK: - Private helpers

function changed(
  state: WolfWaveState,
  patch: Partial<WolfWaveState>,
): WolfWaveState {
  for (const [key, value] of Object.entries(patch)) {
    if (state[key as keyof WolfWaveState] !== value) {
      return { ...state, ...patch };
    }
  }
  return state;
}

function healthChanged(state: WolfWaveState, next: HealthData): boolean {
  const current = state.health;
  return (
    current.music !== next.music ||
    current.twitch !== next.twitch ||
    current.discord !== next.discord ||
    current.discordState !== next.discordState ||
    current.overlay !== next.overlay
  );
}

/** Re-exported for tests that assert on ack handling. */
export type { AckFrame };
