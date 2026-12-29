/**
 * Stand-ins for the two programs the plugin talks to.
 *
 * `StreamDeckHost` speaks the Stream Deck app's side of the plugin socket and
 * launches the built bundle under Node, the way the real app does.
 * `WolfWaveServer` speaks WolfWave's control channel. Everything between them
 * (the bundle, the Elgato SDK, both sockets) is the code that ships.
 */

import { type ChildProcess, spawn } from "node:child_process";
import { readFileSync } from "node:fs";
import net, { type AddressInfo } from "node:net";
import { join } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import WebSocket, { WebSocketServer } from "ws";

export const PLUGIN_UUID = "com.mrdemonwolf.wolfwave";
const DEVICE = "e2e-deck";
const WAIT_MS = 8_000;

type Json = Record<string, unknown>;

/** Polls until `read` returns something truthy, or fails naming what it wanted. */
export async function until<T>(
  what: string,
  read: () => T | undefined | null | false,
  detail: () => string = () => "",
): Promise<T> {
  const deadline = Date.now() + WAIT_MS;
  for (;;) {
    const value = read();
    if (value) return value;
    if (Date.now() > deadline) throw new Error(`Timed out waiting for ${what}. ${detail()}`);
    await sleep(15);
  }
}

export function manifestActions(dir: string): string[] {
  const manifest = JSON.parse(readFileSync(join(dir, "manifest.json"), "utf8")) as { Actions: { UUID: string }[] };
  return manifest.Actions.map((action) => action.UUID.slice(PLUGIN_UUID.length + 1));
}

export class StreamDeckHost {
  /** Everything the plugin sent, oldest first. */
  readonly sent: Json[] = [];
  private socket: WebSocket | null = null;
  private output = "";

  private constructor(
    private readonly server: WebSocketServer,
    private readonly child: ChildProcess,
    private settings: Json,
  ) {}

  /** Launches the plugin and resolves once it has registered. */
  static async launch(dir: string, settings: Json = {}): Promise<StreamDeckHost> {
    const server = new WebSocketServer({ host: "127.0.0.1", port: 0 });
    await new Promise<void>((resolve) => server.once("listening", () => resolve()));
    const info = {
      application: { font: "", language: "en", platform: "mac", platformVersion: "26.0.0", version: "6.5.0.0" },
      colors: {},
      devicePixelRatio: 2,
      devices: [{ id: DEVICE, name: "E2E", size: { columns: 5, rows: 3 }, type: 0 }],
      plugin: { uuid: PLUGIN_UUID, version: "1.0.0.0" },
    };
    const child = spawn(
      process.execPath,
      [
        "bin/plugin.js",
        "-port", String((server.address() as AddressInfo).port),
        "-pluginUUID", PLUGIN_UUID,
        "-registerEvent", "registerPlugin",
        "-info", JSON.stringify(info),
      ],
      { cwd: dir, stdio: ["ignore", "pipe", "pipe"] },
    );
    const host = new StreamDeckHost(server, child, settings);
    child.stdout?.on("data", (chunk) => (host.output += String(chunk)));
    child.stderr?.on("data", (chunk) => (host.output += String(chunk)));
    child.on("error", (error) => (host.output += String(error)));
    server.on("connection", (socket) => {
      host.socket = socket;
      socket.on("message", (data) => host.receive(JSON.parse(String(data)) as Json));
    });
    try {
      await until(
        "the plugin to register",
        () => host.sent.some((m) => m.event === "registerPlugin" && m.uuid === PLUGIN_UUID),
        () => host.output,
      );
    } catch (error) {
      await host.quit();
      throw error;
    }
    return host;
  }

  get running(): boolean {
    return this.child.exitCode === null && this.child.signalCode === null;
  }

  /** Puts a key on the deck. Its context is the action name. */
  show(action: string): void {
    this.keyEvent("willAppear", action);
  }

  press(action: string): void {
    this.keyEvent("keyDown", action);
  }

  release(action: string): void {
    this.keyEvent("keyUp", action);
  }

  /** Opens the settings panel for a key. */
  openPanel(action: string): void {
    this.emit({ event: "propertyInspectorDidAppear", action: `${PLUGIN_UUID}.${action}`, context: action, device: DEVICE });
  }

  /** What the settings panel does on save. */
  saveSettings(settings: Json): void {
    this.settings = settings;
    this.emit({ event: "didReceiveGlobalSettings", payload: { settings } });
  }

  /** A `streamdeck://plugins/message/<UUID>` link, minus that prefix. */
  openLink(url: string): void {
    this.emit({ event: "didReceiveDeepLink", payload: { url } });
  }

  /** The settings the plugin last saved. */
  get savedSettings(): Json {
    return this.settings;
  }

  /** Waits for a key's current image to contain every one of `texts`. */
  async face(action: string, ...texts: string[]): Promise<string> {
    return until(
      `${action} to show ${texts.join(" + ")}`,
      () => {
        const image = this.image(action);
        return image && texts.every((text) => image.includes(`>${text}<`)) ? image : null;
      },
      () => `Last image: ${this.image(action) ?? "manifest default"}\n${this.output}`,
    );
  }

  /** The key's current image as SVG source, or undefined for the manifest image. */
  image(action: string): string | undefined {
    const last = this.latest("setImage", action);
    const image = (last?.payload as Json | undefined)?.image;
    return typeof image === "string" ? image : undefined;
  }

  state(action: string): unknown {
    return (this.latest("setState", action)?.payload as Json | undefined)?.state;
  }

  /** How many times a key flashed its check mark or alert. */
  count(event: "showOk" | "showAlert", action: string): number {
    return this.sent.filter((m) => m.event === event && m.context === action).length;
  }

  /** The last connection phase relayed to an open settings panel. */
  panelPhase(): unknown {
    const last = this.sent.slice().reverse().find((m) => m.event === "sendToPropertyInspector");
    return (last?.payload as Json | undefined)?.phase;
  }

  async quit(): Promise<void> {
    if (this.running) {
      const exited = new Promise<void>((resolve) => this.child.once("exit", () => resolve()));
      if (this.child.kill("SIGKILL")) await exited;
    }
    this.socket?.terminate();
    this.server.close();
  }

  private latest(event: string, context: string): Json | undefined {
    return this.sent.slice().reverse().find((m) => m.event === event && m.context === context);
  }

  private receive(message: Json): void {
    this.sent.push(message);
    if (message.event === "setGlobalSettings") this.settings = message.payload as Json;
    if (message.event === "getGlobalSettings") {
      this.emit({ event: "didReceiveGlobalSettings", id: message.id, payload: { settings: this.settings } });
    }
  }

  private keyEvent(event: string, action: string): void {
    this.emit({
      event,
      action: `${PLUGIN_UUID}.${action}`,
      context: action,
      device: DEVICE,
      payload: { controller: "Keypad", coordinates: { column: 0, row: 0 }, isInMultiAction: false, settings: {}, state: 0 },
    });
  }

  private emit(message: Json): void {
    this.socket?.send(JSON.stringify(message));
  }
}

export class WolfWaveServer {
  /** Commands received, oldest first. */
  readonly commands: Json[] = [];
  /** Subprotocols each connection offered. */
  readonly offered: string[] = [];
  /** Decides the ack for a command. */
  reply: (action: string) => { ok: boolean; error?: string } = () => ({ ok: true });
  private readonly sockets = new Set<WebSocket>();

  private constructor(private readonly server: WebSocketServer) {}

  static async start(port = 0): Promise<WolfWaveServer> {
    const server = new WebSocketServer({ host: "127.0.0.1", port });
    await new Promise<void>((resolve, reject) => {
      server.once("listening", () => resolve());
      server.once("error", reject);
    });
    const app = new WolfWaveServer(server);
    server.on("connection", (socket, request) => {
      app.sockets.add(socket);
      app.offered.push(String(request.headers["sec-websocket-protocol"] ?? ""));
      socket.on("close", () => app.sockets.delete(socket));
      socket.on("message", (data) => {
        const command = JSON.parse(String(data)) as Json;
        app.commands.push(command);
        socket.send(JSON.stringify({ type: "ack", action: command.action, ...app.reply(String(command.action)) }));
      });
      socket.send(JSON.stringify({ type: "welcome", server: "WolfWave", version: "e2e" }));
    });
    return app;
  }

  get port(): number {
    return (this.server.address() as AddressInfo).port;
  }

  broadcast(type: string, data: Json): void {
    for (const socket of this.sockets) socket.send(JSON.stringify({ type, data }));
  }

  async stop(): Promise<void> {
    for (const socket of this.sockets) socket.terminate();
    await new Promise<void>((resolve) => this.server.close(() => resolve()));
  }
}

/** A listener that refuses every token the way WolfWave does: HTTP 400. */
export async function refusingServer(): Promise<{ port: number; stop: () => void }> {
  const server = net.createServer((socket) => {
    socket.on("error", () => {});
    socket.once("data", () => socket.end("HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"));
  });
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  return { port: (server.address() as AddressInfo).port, stop: () => server.close() };
}
