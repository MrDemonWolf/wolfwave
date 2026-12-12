import { once } from "node:events";
import { createRequire } from "node:module";
import net, { type AddressInfo } from "node:net";
import { dirname, join } from "node:path";
import { describe, expect, test } from "bun:test";
import WebSocket, { WebSocketServer, type RawData } from "ws";
import {
  classifyHandshakeError,
  WolfWaveClient,
} from "../src/wolfwave/client.js";
import { PROTOCOL_VERSION } from "../src/wolfwave/protocol.js";

const HEX64 = "a".repeat(64);
/** Settings that pass validation; most tests never dial this port. */
const settings = { port: 8765, token: HEX64 };
/** Upper bound on any awaited socket event, so a hung test fails instead of stalling the run. */
const EVENT_TIMEOUT_MS = 2_000;

/** Rejects with `label` if `promise` has not settled within `EVENT_TIMEOUT_MS`. */
function bounded<T>(promise: Promise<T>, label: string): Promise<T> {
  return new Promise<T>((resolve, reject) => {
    const timer = setTimeout(
      () => reject(new Error(`Timed out waiting for ${label}`)),
      EVENT_TIMEOUT_MS,
    );
    timer.unref?.();
    promise.then(
      (value) => {
        clearTimeout(timer);
        resolve(value);
      },
      (error: unknown) => {
        clearTimeout(timer);
        reject(error);
      },
    );
  });
}

/** Starts a WebSocket server on 127.0.0.1 with an OS-assigned port. */
async function loopbackServer(): Promise<{
  port: number;
  server: WebSocketServer;
}> {
  const server = new WebSocketServer({ host: "127.0.0.1", port: 0 });
  await bounded(once(server, "listening"), "loopback server to listen");
  const address = server.address() as AddressInfo;
  return { port: address.port, server };
}

/** Resolves with the next client socket to connect to `server`. */
async function nextConnection(server: WebSocketServer): Promise<WebSocket> {
  const [socket] = (await bounded(
    once(server, "connection"),
    "WebSocket connection",
  )) as [WebSocket];
  return socket;
}

/** Resolves with the next message on `socket` as text. */
async function nextMessage(socket: WebSocket): Promise<string> {
  const [raw] = (await bounded(
    once(socket, "message"),
    "WebSocket message",
  )) as [RawData];
  return raw.toString();
}

/** Resolves with the first state snapshot whose phase is `connected`. */
function nextConnectedState(
  client: WolfWaveClient,
): Promise<typeof client.currentState> {
  return bounded(
    new Promise<typeof client.currentState>((resolve) => {
      let unsubscribe = () => {};
      unsubscribe = client.onState((snapshot) => {
        if (snapshot.phase === "connected") {
          unsubscribe();
          resolve(snapshot);
        }
      });
    }),
    "welcome state",
  );
}

/** Waits for every peer to close, then closes the server, so no listener leaks between tests. */
async function closeLoopbackServer(server: WebSocketServer): Promise<void> {
  const peerCloses = [...server.clients]
    .filter((socket) => socket.readyState !== WebSocket.CLOSED)
    .map((socket) => once(socket, "close"));
  await bounded(Promise.all(peerCloses), "WebSocket peers to close");

  const closed = bounded(once(server, "close"), "loopback server to close");
  server.close();
  await closed;
}

/** Reaches private socket state for lifecycle details with no public signal. */
type ClientInternals = {
  stopped: boolean;
  settings: unknown;
  socket: {
    readyState: number;
    send: (message: string) => void;
    removeAllListeners: () => void;
    once: (event: "error", listener: () => void) => void;
    close: () => void;
  } | null;
};

function internals(client: WolfWaveClient): ClientInternals {
  return client as unknown as ClientInternals;
}

/** Client lifecycle and ack correlation. Uses real loopback sockets or hand-planted fake sockets, never the network. */
describe("configure / stop", () => {
  test("loopback flow keeps live settings and reconnects after stop", async () => {
    const { port, server } = await loopbackServer();
    const client = new WolfWaveClient();
    const liveSettings = { port, token: HEX64 };
    let connections = 0;
    server.on("connection", () => {
      connections += 1;
    });

    try {
      const firstConnection = nextConnection(server);
      client.configure(liveSettings);
      const first = await firstConnection;
      expect(first.protocol).toBe(`wolfwave.control.${HEX64}`);

      const state = nextConnectedState(client);
      first.send(
        JSON.stringify({
          type: "welcome",
          server: "WolfWave",
          version: "1.2.3",
        }),
      );
      expect(await state).toMatchObject({
        phase: "connected",
        serverVersion: "1.2.3",
      });

      const command = nextMessage(first);
      client.configure({ ...liveSettings });
      const ack = client.sendAwaitingAck("skip");
      expect(JSON.parse(await command)).toEqual({
        type: "command",
        action: "skip",
        protocol: PROTOCOL_VERSION,
      });
      expect(connections).toBe(1);

      first.send(JSON.stringify({ type: "ack", action: "skip", ok: true }));
      await expect(ack).resolves.toEqual({
        kind: "ack",
        action: "skip",
        ok: true,
      });

      const firstClosed = bounded(once(first, "close"), "first socket to close");
      client.stop();
      await firstClosed;

      const secondConnection = nextConnection(server);
      client.configure({ ...liveSettings });
      const second = await secondConnection;
      expect(second.protocol).toBe(`wolfwave.control.${HEX64}`);
      expect(connections).toBe(2);
    } finally {
      client.stop();
      await closeLoopbackServer(server);
    }
  });

  // A malformed token must drop the old socket at once, not keep sending with stale credentials.
  test("invalid reconfiguration immediately revokes the old socket", () => {
    const client = new WolfWaveClient();
    const raw = internals(client);
    let closes = 0;
    let sends = 0;
    raw.stopped = false;
    raw.settings = settings;
    raw.socket = {
      readyState: 1,
      send: () => {
        sends += 1;
      },
      removeAllListeners: () => {},
      once: () => {},
      close: () => {
        closes += 1;
      },
    };

    expect(client.send("skip")).toBe(true);
    expect(sends).toBe(1);

    client.configure({ port: 8765, token: "malformed" });

    expect(closes).toBe(1);
    expect(raw.socket).toBeNull();
    expect(client.send("skip")).toBe(false);
    client.stop();
  });

  // Closing a still-connecting socket emits an error; the client must keep an error
  // listener attached across `removeAllListeners` so that does not crash the process.
  test("retiring a connecting socket keeps an error sink before close", () => {
    const client = new WolfWaveClient();
    const raw = internals(client);
    let hasErrorSink = false;
    let closeSawErrorSink = false;
    raw.socket = {
      readyState: 0,
      send: () => {},
      removeAllListeners: () => {
        hasErrorSink = false;
      },
      once: (event) => {
        if (event === "error") hasErrorSink = true;
      },
      close: () => {
        closeSawErrorSink = hasErrorSink;
      },
    };

    client.stop();

    expect(closeSawErrorSink).toBe(true);
    expect(raw.socket).toBeNull();
  });

  test("stop() leaves the client disconnected", () => {
    const client = new WolfWaveClient();
    client.configure(settings);
    client.stop();
    expect(client.currentState.phase).toBe("disconnected");
  });

  test("send() reports failure when there is no open socket", () => {
    const client = new WolfWaveClient();
    expect(client.send("skip")).toBe(false);
    client.stop();
  });

  test("sendAwaitingAck resolves null with no socket", async () => {
    const client = new WolfWaveClient();
    await expect(client.sendAwaitingAck("skip")).resolves.toBeNull();
    client.stop();
  });

  test("an ack nobody is owed is still delivered to the next press", async () => {
    const client = new WolfWaveClient({ ackTimeoutMs: 1_000 });
    const internals = client as unknown as {
      socket: unknown;
      handleMessage(text: string): void;
    };
    internals.socket = { readyState: WebSocket.OPEN, send() {} };
    const pending = client.sendAwaitingAck("skip");
    internals.handleMessage(
      JSON.stringify({ type: "ack", action: "skip", ok: true }),
    );
    await expect(pending).resolves.toMatchObject({ ok: true });
    internals.socket = null;
  });

  test("a new subscriber immediately receives the current snapshot", () => {
    // Keys added mid-session must render now, not on the next broadcast.
    const client = new WolfWaveClient();
    let seen = 0;
    const unsubscribe = client.onState(() => {
      seen += 1;
    });
    expect(seen).toBe(1);
    unsubscribe();
    client.stop();
  });
});

/** Starts a raw TCP listener on 127.0.0.1. `reply` is written after the first bytes arrive; `null` stays silent. */
async function rawServer(reply: string | null): Promise<{
  port: number;
  server: net.Server;
  close(): Promise<void>;
}> {
  const peers = new Set<net.Socket>();
  const server = net.createServer((peer) => {
    peers.add(peer);
    peer.on("error", () => {});
    peer.on("close", () => peers.delete(peer));
    peer.once("data", () => {
      if (reply !== null) peer.end(reply);
    });
  });
  server.listen(0, "127.0.0.1");
  await bounded(once(server, "listening"), "raw server to listen");
  return {
    port: (server.address() as AddressInfo).port,
    server,
    close: async () => {
      for (const peer of peers) peer.destroy();
      const closed = bounded(once(server, "close"), "raw server to close");
      server.close();
      await closed;
    },
  };
}

/** Resolves with the client's failure verdict the next time one is recorded. */
function nextFailure(client: WolfWaveClient): Promise<string | null> {
  return bounded(
    new Promise<string | null>((resolve) => {
      const unsubscribe = client.onHandshakeFailure(() => {
        unsubscribe();
        resolve(client.handshakeFailure);
      });
    }),
    "handshake failure",
  );
}

/**
 * The npm `ws` client the shipped bundle runs, for the handshake-failure tests.
 *
 * A bare `ws` import under `bun test` is Bun's built-in stand-in, which changes
 * between Bun versions: 1.3.11 (the pinned version CI runs) reports any refused
 * upgrade as "Expected 101 status code" with no HTTP status, and ignores
 * `handshakeTimeout`. Bun doesn't intercept an absolute path into the package,
 * so this loads the real one. The loopback tests keep the built-in client,
 * because the npm client can't finish a real upgrade over Bun 1.3.11's `node:http`.
 */
const requireFromHere = createRequire(import.meta.url);
const NpmWebSocket: typeof WebSocket = requireFromHere(
  join(dirname(requireFromHere.resolve("ws/package.json")), "index.js"),
);

const httpReply = (status: string) =>
  `HTTP/1.1 ${status}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n`;

describe("handshake failures", () => {
  // WolfWave refuses a credential with Network.framework's `.reject`, which is HTTP 400.
  test("classifies WolfWave's 400 as a rejected token and other answers as not WolfWave", () => {
    expect(classifyHandshakeError("Unexpected server response: 400")).toBe("rejected");
    expect(classifyHandshakeError("Unexpected server response: 404")).toBe("unexpected");
    expect(classifyHandshakeError("Unexpected server response: 500")).toBe("unexpected");
    expect(classifyHandshakeError("Opening handshake has timed out")).toBe("unexpected");
    expect(classifyHandshakeError("Server sent no subprotocol")).toBe("unexpected");
    expect(classifyHandshakeError("Invalid Upgrade header")).toBe("unexpected");
    expect(classifyHandshakeError("Parse Error: Expected HTTP/, RTSP/ or ICE/")).toBe("unexpected");
    expect(
      classifyHandshakeError('Malformed_HTTP_Response fetching "http://127.0.0.1:8765/".'),
    ).toBe("unexpected");
    expect(classifyHandshakeError("socket hang up")).toBeNull();
    expect(classifyHandshakeError("read ECONNRESET")).toBeNull();
    expect(classifyHandshakeError("connect ECONNREFUSED 127.0.0.1:8765")).toBeNull();
  });

  test("an HTTP 400 answer reports a rejected token", async () => {
    const raw = await rawServer(httpReply("400 Bad Request"));
    const client = new WolfWaveClient({ webSocket: NpmWebSocket });
    try {
      const failure = nextFailure(client);
      client.configure({ port: raw.port, token: HEX64 });
      expect(await failure).toBe("rejected");
    } finally {
      client.stop();
      await raw.close();
    }
  });

  // The wrong port (another app, or the overlay's web port) must not read as a refused token.
  test("an HTTP 404 answer reports something other than WolfWave", async () => {
    const raw = await rawServer(httpReply("404 Not Found"));
    const client = new WolfWaveClient({ webSocket: NpmWebSocket });
    try {
      const failure = nextFailure(client);
      client.configure({ port: raw.port, token: HEX64 });
      expect(await failure).toBe("unexpected");
    } finally {
      client.stop();
      await raw.close();
    }
  });

  test("a non-HTTP banner reports something other than WolfWave", async () => {
    const raw = await rawServer("SSH-2.0-OpenSSH_9.6\r\n");
    const client = new WolfWaveClient({ webSocket: NpmWebSocket });
    try {
      const failure = nextFailure(client);
      client.configure({ port: raw.port, token: HEX64 });
      expect(await failure).toBe("unexpected");
    } finally {
      client.stop();
      await raw.close();
    }
  });

  // Once whatever answered is gone, the panel must stop naming it.
  test("a verdict clears when a later attempt finds nothing listening", async () => {
    const raw = await rawServer(httpReply("404 Not Found"));
    const client = new WolfWaveClient({ webSocket: NpmWebSocket });
    try {
      const failure = nextFailure(client);
      client.configure({ port: raw.port, token: HEX64 });
      expect(await failure).toBe("unexpected");
      // Close the listener: the next retry (about 1 s later) is refused outright.
      const cleared = nextFailure(client);
      await raw.close();
      expect(await cleared).toBeNull();
      expect(client.handshakeFailure).toBeNull();
    } finally {
      client.stop();
    }
  });

  // Without a handshake timeout the socket would sit in CONNECTING forever and never retry.
  test("a listener that never answers the upgrade is abandoned", async () => {
    const raw = await rawServer(null);
    const client = new WolfWaveClient({ handshakeTimeoutMs: 100, webSocket: NpmWebSocket });
    try {
      const failure = nextFailure(client);
      client.configure({ port: raw.port, token: HEX64 });
      expect(await failure).toBe("unexpected");
      expect(client.currentState.phase).toBe("disconnected");
    } finally {
      client.stop();
      await raw.close();
    }
  });

  test("an open socket that never says welcome is closed", async () => {
    const { port, server } = await loopbackServer();
    const client = new WolfWaveClient({ welcomeTimeoutMs: 100 });
    try {
      const connection = nextConnection(server);
      const failure = nextFailure(client);
      client.configure({ port, token: HEX64 });
      const peer = await connection;
      const peerClosed = bounded(once(peer, "close"), "silent socket to close");
      expect(await failure).toBe("unexpected");
      await peerClosed;
      expect(client.currentState.phase).toBe("disconnected");
    } finally {
      client.stop();
      await closeLoopbackServer(server);
    }
  });
});

describe("ack timeouts", () => {
  // The ack has no request id, so after a timeout the only unambiguous ack is one on a new socket.
  test("a timed-out press retires its socket and is never replayed", async () => {
    const { port, server } = await loopbackServer();
    const client = new WolfWaveClient({ ackTimeoutMs: 100 });
    const welcome = JSON.stringify({ type: "welcome", server: "WolfWave", version: "1.2.3" });
    try {
      const firstConnection = nextConnection(server);
      client.configure({ port, token: HEX64 });
      const first = await firstConnection;
      const firstCommands: string[] = [];
      first.on("message", (raw: RawData) => firstCommands.push(raw.toString()));
      let connected = nextConnectedState(client);
      first.send(welcome);
      await connected;

      const secondConnection = nextConnection(server);
      const firstClosed = bounded(once(first, "close"), "timed-out socket to close");
      await expect(client.sendAwaitingAck("skip")).resolves.toBeNull();
      await firstClosed;

      const second = await secondConnection;
      // Record everything the new connection carries, from its first byte, so a
      // resent `skip` (on open or on welcome) would show up here.
      const secondCommands: string[] = [];
      second.on("message", (raw: RawData) => secondCommands.push(raw.toString()));
      connected = nextConnectedState(client);
      second.send(welcome);
      await connected;

      const command = nextMessage(second);
      const press = client.sendAwaitingAck("skip");
      expect(JSON.parse(await command)).toMatchObject({ type: "command", action: "skip" });
      second.send(JSON.stringify({ type: "ack", action: "skip", ok: true }));
      await expect(press).resolves.toMatchObject({ ok: true });
      // One command per press: the timed-out one went out once and was not resent.
      expect(firstCommands).toHaveLength(1);
      expect(secondCommands).toHaveLength(1);
    } finally {
      client.stop();
      await closeLoopbackServer(server);
    }
  });
});
