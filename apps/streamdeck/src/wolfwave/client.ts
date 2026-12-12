/**
 * The plugin's single connection to WolfWave.
 *
 * One socket is shared by every key: the app broadcasts `queue_state` / `health`
 * to all connected clients, so opening a socket per action would multiply the
 * broadcast fan-out for no benefit. Actions subscribe to state changes and send
 * commands through this client.
 *
 * Reconnects with capped exponential backoff, because "WolfWave isn't running
 * yet" is the normal state when a Stream Deck boots before the Mac finishes
 * logging in.
 */

import WebSocket from "ws";
import {
  encodeCommand,
  parseFrame,
  socketURL,
  tokenSubprotocol,
  type AckFrame,
  type WolfWaveAction,
  type ProgressData,
} from "./protocol.js";
import {
  initialState,
  reduce,
  sameTrack,
  withPhase,
  type WolfWaveState,
} from "./state.js";

export interface ClientSettings {
  port: number;
  token: string;
}

const RECONNECT_BASE_MS = 1_000;
const RECONNECT_MAX_MS = 30_000;

/**
 * How long a key waits for its ack before giving up and showing an alert.
 * Generous: `play_pause` and `skip` cross an Apple Event round trip, which is
 * slow when Music.app is busy.
 */
const ACK_TIMEOUT_MS = 5_000;

/**
 * How long the WebSocket upgrade may take. Something that accepts the TCP
 * connection but never answers the upgrade would otherwise hold the socket in
 * CONNECTING forever, and no `close` ever arrives to schedule a retry.
 */
const HANDSHAKE_TIMEOUT_MS = 5_000;

/**
 * How long an open socket may stay silent before its `welcome` frame. WolfWave
 * sends `welcome` the moment a connection is ready, so silence means whatever
 * accepted the upgrade is not WolfWave (or is wedged).
 */
const WELCOME_TIMEOUT_MS = 5_000;

/**
 * The HTTP status WolfWave answers a refused credential with. Network.framework's
 * `NWProtocolWebSocket.Response(status: .reject)` sends `400 Bad Request`.
 */
const REJECTED_HANDSHAKE_STATUS = 400;

/**
 * Why the last connection attempt failed, when it reached *something*.
 *
 * - `rejected`: WolfWave answered and refused the token (HTTP 400).
 * - `unexpected`: something answered that is not WolfWave: another HTTP status,
 *   a listener that never finished the upgrade, or a socket that never said
 *   `welcome`. Usually the wrong port.
 *
 * `null` covers both "connected" and "nothing is listening": a refused TCP
 * connection is the normal state while WolfWave isn't running.
 */
export type HandshakeFailure = "rejected" | "unexpected";

interface PendingAck {
  resolve: (ack: AckFrame | null) => void;
  timer: ReturnType<typeof setTimeout>;
}

/**
 * `ws` handshake errors (lib/websocket.js) that mean a listener answered but is
 * not WolfWave: it never finished the upgrade, or it is some other WebSocket
 * server. WolfWave always echoes the offered subprotocol.
 */
const NOT_WOLFWAVE_HANDSHAKE_ERRORS = new Set([
  "Opening handshake has timed out",
  "Invalid Sec-WebSocket-Accept header",
  "Invalid Upgrade header",
  "Server sent no subprotocol",
  "Server sent an invalid subprotocol",
]);

/**
 * Prefixes of the HTTP parser error a non-HTTP reply raises (an SSH banner, a
 * raw TCP service). Node and Bun 1.4+ say `Parse Error: …`; Bun 1.3's
 * `node:http`, which CI pins for the tests, says `Malformed_HTTP_Response …`.
 */
const NON_HTTP_REPLY_PREFIXES = ["Parse Error:", "Malformed_HTTP_Response"];

/** Sorts a pre-`open` socket error into a {@link HandshakeFailure}, or `null` when nothing answered. */
export function classifyHandshakeError(message: string): HandshakeFailure | null {
  const status = /^Unexpected server response: (\d{3})/.exec(message);
  if (status) {
    return Number(status[1]) === REJECTED_HANDSHAKE_STATUS ? "rejected" : "unexpected";
  }
  const nonHTTPReply = NON_HTTP_REPLY_PREFIXES.some((prefix) => message.startsWith(prefix));
  return nonHTTPReply || NOT_WOLFWAVE_HANDSHAKE_ERRORS.has(message) ? "unexpected" : null;
}

export class WolfWaveClient {
  private socket: WebSocket | null = null;
  private settings: ClientSettings | null = null;
  private state: WolfWaveState = initialState;
  private reconnectTimer: ReturnType<typeof setTimeout> | null = null;
  private attempt = 0;
  /** Set while `stop()` is in effect so a close event doesn't reconnect. */
  private stopped = true;

  private readonly stateListeners = new Set<(s: WolfWaveState) => void>();
  private progress: ProgressData | null = null;
  private readonly progressListeners = new Set<(progress: ProgressData | null) => void>();
  private readonly ackListeners = new Set<(a: AckFrame) => void>();
  /**
   * Keys awaiting an ack, bucketed by action token and resolved FIFO.
   *
   * The app's ack carries the action but no correlation id, so two keys bound to
   * the same action are matched in press order. That's the best available
   * correlation without a protocol change, and it's correct for the common case
   * of one key per action.
   */
  private readonly pendingAcks = new Map<string, PendingAck[]>();
  /**
   * Why the last attempt failed when something answered, so the Property
   * Inspector can tell a refused token from the wrong port. See
   * {@link HandshakeFailure}.
   */
  private failure: HandshakeFailure | null = null;
  private readonly failureListeners = new Set<() => void>();
  /** Closes an open socket that never sends `welcome`. */
  private welcomeTimer: ReturnType<typeof setTimeout> | null = null;
  private readonly ackTimeoutMs: number;
  private readonly handshakeTimeoutMs: number;
  private readonly welcomeTimeoutMs: number;
  private readonly WebSocketClass: typeof WebSocket;

  constructor(
    options: {
      ackTimeoutMs?: number;
      handshakeTimeoutMs?: number;
      welcomeTimeoutMs?: number;
      /**
       * The class that dials WolfWave. Defaults to `ws`, which the shipped
       * bundle resolves to the npm package. Under `bun test` the bare `ws`
       * import is Bun's built-in stand-in, so the handshake-failure tests pass
       * the npm class here to check the error text the plugin really sees.
       */
      webSocket?: typeof WebSocket;
    } = {},
  ) {
    this.ackTimeoutMs = options.ackTimeoutMs ?? ACK_TIMEOUT_MS;
    this.handshakeTimeoutMs = options.handshakeTimeoutMs ?? HANDSHAKE_TIMEOUT_MS;
    this.welcomeTimeoutMs = options.welcomeTimeoutMs ?? WELCOME_TIMEOUT_MS;
    this.WebSocketClass = options.webSocket ?? WebSocket;
  }

  // MARK: - Public API

  get currentState(): WolfWaveState {
    return this.state;
  }

  get currentProgress(): ProgressData | null {
    return this.progress;
  }

  onProgress(listener: (progress: ProgressData | null) => void): () => void {
    this.progressListeners.add(listener);
    return () => this.progressListeners.delete(listener);
  }

  onState(listener: (state: WolfWaveState) => void): () => void {
    this.stateListeners.add(listener);
    // Hand the new subscriber the current snapshot so a key added mid-session
    // renders correctly instead of waiting for the next broadcast.
    listener(this.state);
    return () => this.stateListeners.delete(listener);
  }

  /** Why the last attempt failed when something answered; `null` otherwise. */
  get handshakeFailure(): HandshakeFailure | null {
    return this.failure;
  }

  /**
   * Fires each time an attempt fails with a {@link HandshakeFailure}, and when
   * a later attempt clears one by finding nothing listening, even if the phase
   * did not change.
   */
  onHandshakeFailure(listener: () => void): () => void {
    this.failureListeners.add(listener);
    return () => this.failureListeners.delete(listener);
  }

  onAck(listener: (ack: AckFrame) => void): () => void {
    this.ackListeners.add(listener);
    return () => this.ackListeners.delete(listener);
  }

  /**
   * Points the client at a WolfWave install and connects.
   *
   * Safe to call repeatedly — settings that haven't changed are a no-op, so the
   * Property Inspector can push on every keystroke without thrashing the socket.
   *
   * The `!this.stopped` term is load-bearing: clearing the token calls `stop()`
   * but leaves the last settings cached, so re-entering the *same* token would
   * otherwise match the cache, return early, and never reconnect — leaving every
   * key on "Offline" until Stream Deck restarts.
   */
  configure(settings: ClientSettings): void {
    if (
      !this.stopped &&
      this.settings &&
      this.settings.port === settings.port &&
      this.settings.token === settings.token
    ) {
      return;
    }
    // A configuration change revokes the old authority synchronously. Do not
    // leave an authenticated socket usable until the zero-delay reconnect runs.
    this.clearTimer();
    this.closeSocket();
    this.flushPending();
    this.setProgress(null);
    this.setState(withPhase(this.state, "disconnected"));
    this.settings = settings;
    this.failure = null;
    this.attempt = 0;
    this.stopped = false;
    this.reconnect(0);
  }

  /** Closes the socket and stops reconnecting. */
  stop(): void {
    this.stopped = true;
    this.clearTimer();
    this.closeSocket();
    this.flushPending();
    this.setProgress(null);
    this.setState(withPhase(this.state, "disconnected"));
  }

  /**
   * Sends a command. Returns false when there is no open socket, so the caller
   * can show an alert instead of silently dropping the key press.
   */
  send(action: WolfWaveAction, args?: Record<string, string>): boolean {
    if (this.socket?.readyState !== WebSocket.OPEN) return false;
    this.socket.send(encodeCommand(action, args));
    return true;
  }

  /**
   * Sends a command and resolves with its ack.
   *
   * Resolves `null` when there's no open socket, or when no ack arrives within
   * the ack timeout — both mean "show an alert", so the caller doesn't
   * need to tell them apart.
   *
   * A timeout retires the socket that carried the command. The app's ack has
   * no request id, so a late ack for this press would be indistinguishable
   * from the next press's and could flip that key to the wrong outcome. On a
   * fresh connection every ack belongs to a command sent on it. The command is
   * never replayed: the app may still have acted on it.
   */
  sendAwaitingAck(
    action: WolfWaveAction,
    args?: Record<string, string>,
  ): Promise<AckFrame | null> {
    const socket = this.socket;
    if (!this.send(action, args)) return Promise.resolve(null);

    return new Promise<AckFrame | null>((resolve) => {
      const queue = this.pendingAcks.get(action) ?? [];
      const pending: PendingAck = {
        resolve,
        timer: setTimeout(() => {
          this.removePending(action, pending);
          resolve(null);
          this.retireSocket(socket);
        }, this.ackTimeoutMs),
      };
      pending.timer.unref?.();
      queue.push(pending);
      this.pendingAcks.set(action, queue);
    });
  }

  // MARK: - Connection lifecycle

  private connect(): void {
    const settings = this.settings;
    if (!settings || this.stopped) return;

    // Retire any previous authority before validating replacement settings.
    this.closeSocket();

    const subprotocol = tokenSubprotocol(settings.token);
    if (!subprotocol) {
      // A malformed token can never succeed, so don't burn a reconnect loop on
      // it — surface it and wait for the Property Inspector to fix it.
      this.setState(withPhase(this.state, "unauthorized"));
      return;
    }

    const socket = new this.WebSocketClass(
      socketURL(settings.port),
      [subprotocol],
      { handshakeTimeout: this.handshakeTimeoutMs },
    );
    this.socket = socket;

    socket.on("message", (raw: WebSocket.RawData) => {
      this.handleMessage(raw.toString());
    });

    socket.on("open", () => {
      // Backoff and the failure verdict reset on `welcome`, not here: an open
      // socket that never says `welcome` is not WolfWave, and must keep
      // backing off instead of retrying every second.
      this.clearWelcomeTimer();
      this.welcomeTimer = setTimeout(() => {
        this.welcomeTimer = null;
        if (socket !== this.socket) return;
        this.recordFailure("unexpected");
        // `terminate` emits `close`, which flushes and schedules the retry.
        socket.terminate();
      }, this.welcomeTimeoutMs);
      this.welcomeTimer.unref?.();
    });

    socket.on("close", () => {
      if (socket !== this.socket) return;
      this.clearWelcomeTimer();
      this.socket = null;
      this.flushPending();
      this.setState(withPhase(this.state, "disconnected"));
      this.scheduleReconnect();
    });

    socket.on("error", (error: Error) => {
      // `ws` always follows an error with a close, which is where the reconnect
      // is scheduled. Handling it here too would double-schedule; this only
      // records *why*. A refused TCP connection (WolfWave not running) is not
      // a failure, and it replaces an older verdict: whatever answered before
      // is gone, so the panel must stop blaming the token or the port.
      if (socket !== this.socket) return;
      this.recordFailure(classifyHandshakeError(error?.message ?? ""));
    });
  }

  /** Stores the verdict and tells listeners when it changed (or is a failure, which they re-announce). */
  private recordFailure(failure: HandshakeFailure | null): void {
    if (failure === null && this.failure === null) return;
    this.failure = failure;
    for (const listener of this.failureListeners) listener();
  }

  private clearWelcomeTimer(): void {
    if (this.welcomeTimer) {
      clearTimeout(this.welcomeTimer);
      this.welcomeTimer = null;
    }
  }

  /**
   * Drops `socket` after an ack timeout and reconnects at once. A no-op when
   * that socket is already gone (a reconnect or a settings change beat the
   * timer). Other keys still waiting on it fail now rather than at their own
   * timeouts, since their acks could be just as ambiguous.
   */
  private retireSocket(socket: WebSocket | null): void {
    if (!socket || socket !== this.socket || this.stopped) return;
    this.clearTimer();
    this.closeSocket();
    this.flushPending();
    this.setState(withPhase(this.state, "disconnected"));
    this.reconnect(0);
  }

  private handleMessage(text: string): void {
    const frame = parseFrame(text);
    if (!frame) return;

    if (frame.kind === "welcome") {
      this.clearWelcomeTimer();
      this.attempt = 0;
      this.failure = null;
    }

    if (frame.kind === "ack") {
      this.resolvePending(frame);
      for (const listener of this.ackListeners) listener(frame);
    }

    const previous = this.state;
    this.setState(reduce(previous, frame));
    if (frame.kind === "now_playing" || frame.kind === "progress") {
      this.setProgress(frame.data);
    } else if (frame.kind === "playback_state" && !sameTrack(previous, frame.data)) {
      this.setProgress(null);
    }
  }

  private resolvePending(ack: AckFrame): void {
    const queue = this.pendingAcks.get(ack.action);
    const pending = queue?.shift();
    if (!pending) return;
    if (queue && queue.length === 0) this.pendingAcks.delete(ack.action);
    clearTimeout(pending.timer);
    pending.resolve(ack);
  }

  private removePending(action: string, pending: PendingAck): void {
    const queue = this.pendingAcks.get(action);
    if (!queue) return;
    const index = queue.indexOf(pending);
    if (index >= 0) queue.splice(index, 1);
    if (queue.length === 0) this.pendingAcks.delete(action);
  }

  /**
   * Fails every in-flight ack wait. Called when the socket drops so keys show
   * an alert immediately instead of sitting until their individual timeouts.
   */
  private flushPending(): void {
    for (const queue of this.pendingAcks.values()) {
      for (const pending of queue) {
        clearTimeout(pending.timer);
        pending.resolve(null);
      }
    }
    this.pendingAcks.clear();
  }

  private scheduleReconnect(): void {
    if (this.stopped) return;
    const delay = Math.min(
      RECONNECT_BASE_MS * 2 ** this.attempt,
      RECONNECT_MAX_MS,
    );
    this.attempt += 1;
    this.reconnect(delay);
  }

  private reconnect(delayMs: number): void {
    this.clearTimer();
    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = null;
      this.connect();
    }, delayMs);
    // Don't hold the plugin process open purely to retry a socket.
    this.reconnectTimer.unref?.();
  }

  private clearTimer(): void {
    if (this.reconnectTimer) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = null;
    }
  }

  private closeSocket(): void {
    this.clearWelcomeTimer();
    if (!this.socket) return;
    const socket = this.socket;
    this.socket = null;
    // Drop handlers first: otherwise this deliberate close fires the `close`
    // handler and schedules a reconnect we're about to supersede.
    socket.removeAllListeners();
    // `ws` emits an asynchronous error when a CONNECTING handshake is aborted.
    // Keep one sink installed so that deliberate retirement cannot become an
    // unhandled EventEmitter `error` and terminate the Stream Deck plugin.
    socket.once("error", () => {});
    socket.close();
  }

  private setState(next: WolfWaveState): void {
    if (next === this.state) return;
    this.state = next;
    if (next.phase !== "connected") this.setProgress(null);
    for (const listener of this.stateListeners) listener(next);
  }

  private setProgress(progress: ProgressData | null): void {
    this.progress = progress;
    for (const listener of this.progressListeners) listener(progress);
  }
}
