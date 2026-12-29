/**
 * End to end: the built bundle, running under Node, between a stand-in Stream
 * Deck app and a stand-in WolfWave. The unit suites cover each rule; these
 * cover the journeys that only break when the pieces are joined up.
 *
 * Run with `bun run test:e2e`; see `run.ts` for why this is not a `bun test` file.
 */

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { afterEach, beforeEach, describe, test } from "node:test";
import { setTimeout as sleep } from "node:timers/promises";
import { PROTOCOL_VERSION, TOKEN_SUBPROTOCOL_PREFIX } from "../../src/wolfwave/protocol.js";
import { StreamDeckHost, WolfWaveServer, manifestActions, refusingServer, until } from "./harness.js";

const TOKEN = "a".repeat(64);
const OPTIONS = { timeout: 30_000 };

const pluginDir = process.env.WOLFWAVE_E2E_PLUGIN_DIR ?? "";
assert.ok(pluginDir, "Run this through `bun run test:e2e`");

describe("first run", () => {
  test("every key says Offline until a token is saved, then goes live", OPTIONS, async () => {
    const app = await WolfWaveServer.start();
    const deck = await StreamDeckHost.launch(pluginDir);
    try {
      const actions = manifestActions(pluginDir);
      assert.equal(actions.length, 13);
      for (const action of actions) deck.show(action);
      for (const action of actions) await deck.face(action, "Offline");
      assert.deepEqual(app.offered, []);

      deck.openPanel("queuehold");
      deck.saveSettings({ token: TOKEN, port: app.port });
      await until("the panel to hear Connected", () => deck.panelPhase() === "connected");
      assert.deepEqual(app.offered, [TOKEN_SUBPROTOCOL_PREFIX + TOKEN]);
      app.broadcast("queue_state", { count: 7, pending: 0, held: false, audience: "everyone" });
      await deck.face("queuehold", "HOLD", "7");
      assert.equal(deck.image("playpause"), undefined);
    } finally {
      await deck.quit();
      await app.stop();
    }
  });

  test("WolfWave's Connect link connects and saves without a paste", OPTIONS, async () => {
    const app = await WolfWaveServer.start();
    const deck = await StreamDeckHost.launch(pluginDir);
    try {
      deck.show("queuehold");
      await deck.face("queuehold", "Offline");
      deck.openLink(`/connect?streamdeck=hidden#token=${TOKEN}&port=${app.port}`);
      await until("the settings to be saved", () => deck.savedSettings.token === TOKEN && deck.savedSettings.port === app.port);
      await until("the connection", () => app.offered.length === 1);
      app.broadcast("queue_state", { count: 3, pending: 0, held: false, audience: "everyone" });
      await deck.face("queuehold", "HOLD", "3");

      // A stray link must not knock a live deck offline.
      deck.openLink(`/connect#token=${"b".repeat(64)}&port=1`);
      await sleep(300);
      assert.equal(deck.savedSettings.token, TOKEN);
      app.broadcast("queue_state", { count: 5, pending: 0, held: false, audience: "everyone" });
      await deck.face("queuehold", "HOLD", "5");
    } finally {
      await deck.quit();
      await app.stop();
    }
  });

  test("a Connect link that never connects leaves the saved token alone", OPTIONS, async () => {
    // WolfWave is closed: a free port, then nothing listening on it.
    let app = await WolfWaveServer.start();
    const { port } = app;
    await app.stop();
    const deck = await StreamDeckHost.launch(pluginDir, { token: TOKEN, port });
    try {
      deck.show("queuehold");
      await deck.face("queuehold", "Offline");
      deck.openLink(`/connect#token=${"b".repeat(64)}&port=1`);
      await sleep(300);
      app = await WolfWaveServer.start(port);
      // The trial lasts 10 s, longer than one `until` waits.
      await sleep(9_000);
      await until("the saved token to reconnect", () => app.offered.length > 0);
      assert.equal(app.offered[0], TOKEN_SUBPROTOCOL_PREFIX + TOKEN);
      assert.deepEqual(deck.savedSettings, { token: TOKEN, port });
    } finally {
      await deck.quit();
      await app.stop();
    }
  });

  test("the installed bundle loads as ESM without help from a parent folder", () => {
    const { type } = JSON.parse(readFileSync(join(pluginDir, "bin", "package.json"), "utf8")) as { type: string };
    assert.equal(type, "module");
  });

  test("a refused token is reported to the settings panel", OPTIONS, async () => {
    const refusing = await refusingServer();
    const deck = await StreamDeckHost.launch(pluginDir, { token: TOKEN, port: refusing.port });
    try {
      deck.show("skip");
      deck.openPanel("skip");
      await until("the panel to hear rejected", () => deck.panelPhase() === "rejected");
      await deck.face("skip", "Offline");
    } finally {
      await deck.quit();
      refusing.stop();
    }
  });
});

describe("mid-stream", () => {
  let app: WolfWaveServer;
  let deck: StreamDeckHost;

  beforeEach(async () => {
    app = await WolfWaveServer.start();
    deck = await StreamDeckHost.launch(pluginDir, { token: TOKEN, port: app.port });
    for (const action of manifestActions(pluginDir)) deck.show(action);
    deck.openPanel("skip");
    await until("a live connection", () => deck.panelPhase() === "connected");
  });
  afterEach(async () => {
    await deck?.quit();
    await app?.stop();
  });

  const sentActions = () => app.commands.map((command) => command.action);

  test("keys follow playback, the queue, the audience, and the overlay", OPTIONS, async () => {
    app.broadcast("now_playing", { track: "Howl", artist: "", album: "", duration: 200, elapsed: 65, isPlaying: true, artworkURL: "" });
    app.broadcast("queue_state", { count: 4, pending: 2, held: true, audience: "modsOnly" });
    app.broadcast("health", { music: true, twitch: true, discord: false, discordState: "off", overlay: true });

    await deck.face("nowplaying", "Howl");
    await deck.face("tracktime", "1:05");
    await deck.face("queuehold", "RESUME", "4");
    await deck.face("approvenext", "APPROVE", "2");
    await deck.face("clearqueue", "CLEAR", "4");
    await deck.face("cycleaudience", "MOD");
    await until("Play / Pause and Overlay to light up", () => deck.state("playpause") === 1 && deck.state("overlaytoggle") === 1);
  });

  test("a press runs the command and flashes the result", OPTIONS, async () => {
    deck.press("skip");
    await until("a check mark", () => deck.count("showOk", "skip") === 1);
    assert.deepEqual(app.commands, [{ type: "command", action: "skip", protocol: PROTOCOL_VERSION }]);

    app.reply = () => ({ ok: false, error: "empty" });
    deck.press("rejectcurrent");
    await until("an alert", () => deck.count("showAlert", "rejectcurrent") === 1);
    assert.equal(deck.count("showOk", "rejectcurrent"), 0);
  });

  test("Hold becomes Resume once WolfWave says the queue is held", OPTIONS, async () => {
    deck.press("queuehold");
    await until("hold_queue", () => sentActions().includes("hold_queue"));
    app.broadcast("queue_state", { count: 1, pending: 0, held: true, audience: "everyone" });
    await deck.face("queuehold", "RESUME", "1");
    deck.press("queuehold");
    await until("resume_queue", () => sentActions().includes("resume_queue"));
  });

  test("Clear Queue and Block Requester ignore a tap and need a hold", OPTIONS, async () => {
    for (const action of ["clearqueue", "blockrequester"]) {
      deck.press(action);
      deck.release(action);
      await until(`${action} to alert`, () => deck.count("showAlert", action) === 1);
    }
    assert.deepEqual(app.commands, []);

    deck.press("clearqueue");
    deck.press("blockrequester");
    await sleep(950);
    assert.deepEqual(app.commands, []);
    deck.release("clearqueue");
    deck.release("blockrequester");
    await until("both commands", () => app.commands.length === 2);
    assert.deepEqual(sentActions().sort(), ["block_requester", "clear_queue"]);
  });

  test("a WolfWave that speaks a newer protocol turns every key to Update", OPTIONS, async () => {
    app.reply = () => ({ ok: false, error: "protocol" });
    deck.press("playpause");
    for (const action of manifestActions(pluginDir)) await deck.face(action, "Update");
  });

  test("keys go Offline when WolfWave quits and recover when it returns", OPTIONS, async () => {
    app.broadcast("queue_state", { count: 9, pending: 0, held: false, audience: "everyone" });
    await deck.face("clearqueue", "CLEAR", "9");

    const { port } = app;
    await app.stop();
    await deck.face("clearqueue", "Offline");
    await deck.face("skip", "Offline");
    deck.press("skip");
    await until("an offline press to alert", () => deck.count("showAlert", "skip") === 1);

    app = await WolfWaveServer.start(port);
    await until("the plugin to reconnect", () => app.offered.length === 1 && deck.panelPhase() === "connected");
    app.broadcast("queue_state", { count: 2, pending: 0, held: false, audience: "everyone" });
    await deck.face("clearqueue", "CLEAR", "2");
    await until("Next Track to get its own art back", () => deck.image("skip") === undefined);
    // The press made while offline must not run now.
    assert.deepEqual(app.commands, []);
    assert.equal(deck.running, true);
  });
});
