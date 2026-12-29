/**
 * WolfWave Stream Deck plugin entry point.
 *
 * Owns the single {@link WolfWaveClient} shared by every key, wires connection
 * settings from global settings (so the streamer configures port/control token once
 * rather than per key), and registers the v3 action set.
 */

import streamDeck from "@elgato/streamdeck";
import { ACTION_CLASSES } from "./actions/index.js";
import { connectionStatus } from "./connection-status.js";
import { type ConnectRequest, parseConnectLink } from "./deep-link.js";
import { WolfWaveClient } from "./wolfwave/client.js";
import { DEFAULT_PORT } from "./wolfwave/protocol.js";

// SDK v3's default settings behavior requires Stream Deck 7.1, and `connect()`
// throws when the manifest's `Software.MinimumVersion` is lower. The manifest
// still supports 6.5, so keep the v2 behavior: `onDidReceiveGlobalSettings`
// also fires for `getGlobalSettings()`, which `applySettings` handles fine.
streamDeck.settings.useLegacySettingsBehavior = true;

const client = new WolfWaveClient();

for (const ActionClass of ACTION_CLASSES) {
  streamDeck.actions.registerAction(new ActionClass(client));
}

/**
 * Tells the open Property Inspector whether WolfWave accepted the token. A
 * panel can only check the token's shape, so without this a wrong-but-valid
 * token reads as "looks right" while every key says Offline.
 */
function pushConnectionStatus(): void {
  const message = connectionStatus(
    client.currentState,
    client.handshakeFailure,
  );
  // No panel open is the normal case; a failed send must never reach the
  // process as an unhandled rejection.
  try {
    streamDeck.ui.sendToPropertyInspector(message).catch(() => {});
  } catch {
    // Same: nothing to tell.
  }
}

// Re-push on every state change, on a failed handshake, and whenever a panel opens.
client.onState(pushConnectionStatus);
client.onHandshakeFailure(pushConnectionStatus);
streamDeck.ui.onDidAppear(pushConnectionStatus);

/**
 * Applies connection settings.
 *
 * Settings arrive as untyped JSON from the Property Inspector, so each field is
 * read defensively rather than trusted — a hand-edited settings file shouldn't
 * be able to hand the socket a non-string token.
 *
 * The control channel is fixed to loopback so a credential copied into Stream Deck cannot authorize commands from another machine.
 */
function applySettings(settings: Record<string, unknown>): void {
  const port = readPort(settings.port);
  const token = readString(settings.token);

  if (!token) {
    // Nothing to connect with yet — first run, before the streamer has pasted
    // their token, or they cleared it. `stop()` disconnects, so keys render
    // "Offline". "Token?" is for a non-empty token that is not 64 hex
    // characters; `WolfWaveClient.connect` raises that.
    client.stop();
    return;
  }

  client.configure({ port, token });
}

/** Trimmed string, or `""` for anything that is not a string. */
function readString(value: unknown): string {
  return typeof value === "string" ? value.trim() : "";
}

/** The port if it is an integer in 1-65535, else `DEFAULT_PORT`. */
function readPort(value: unknown): number {
  if (typeof value !== "number" || !Number.isInteger(value)) return DEFAULT_PORT;
  return value > 0 && value <= 65535 ? value : DEFAULT_PORT;
}

/** The settings Stream Deck holds: what a Connect link that fails goes back to. */
let saved: Awaited<ReturnType<typeof streamDeck.settings.getGlobalSettings>> = {};
/** A Connect link being tried. Saved only once it connects. */
let trial: { request: ConnectRequest; timer: NodeJS.Timeout } | null = null;
/** Long enough for one full attempt: 5 s to open the socket, 5 s for `welcome`. */
const LINK_TRIAL_MS = 10_000;

function endTrial(): void {
  if (trial) clearTimeout(trial.timer);
  trial = null;
}

function useSaved(settings: typeof saved): void {
  endTrial();
  saved = settings;
  applySettings(settings);
  // Re-pasting the same token is a no-op for the client, so no state change
  // fires and the panel would be left showing format-only feedback. Answer
  // every save with the current verdict.
  pushConnectionStatus();
}

streamDeck.settings.onDidReceiveGlobalSettings((ev) => useSaved(ev.settings));

/**
 * WolfWave's Connect button. Dials with the link's token and port, and saves
 * them only if WolfWave accepts them, so a stray link can't replace a working
 * token. Ignored while connected; see `deep-link.ts`.
 */
streamDeck.system.onDidReceiveDeepLink(async (ev) => {
  const request = parseConnectLink(ev.url);
  // A link can be what launched the plugin. Loading the settings ends a trial.
  await loaded;
  if (!request || client.currentState.phase === "connected") return;
  endTrial();
  trial = { request, timer: setTimeout(() => useSaved(saved), LINK_TRIAL_MS) };
  applySettings({ ...request });
  pushConnectionStatus();
});

client.onState((state) => {
  if (!trial || state.phase !== "connected") return;
  saved = { ...saved, ...trial.request };
  endTrial();
  // Not saved is still connected for this session.
  streamDeck.settings.setGlobalSettings(saved).catch(() => {});
});

const loaded = streamDeck
  .connect()
  .then(() => streamDeck.settings.getGlobalSettings())
  .then(useSaved);
await loaded;
