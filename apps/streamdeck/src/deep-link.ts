/**
 * The Connect link WolfWave opens so nobody has to paste a token.
 *
 * `streamdeck://plugins/message/<UUID>/connect#token=<64 hex>&port=<port>`,
 * built by `StreamDeckPluginSetup.connectURL` in the app. The credential rides
 * in the fragment, the part of a URL that is never sent to a server.
 *
 * Any app or web page can open a `streamdeck://` link, so this reads the link
 * defensively and `plugin.ts` ignores it while a connection is already live and
 * saves it only once WolfWave accepts it: a stray link must not be able to
 * knock a working deck offline or replace its token.
 */

import { tokenSubprotocol } from "./wolfwave/protocol.js";

export interface ConnectRequest {
  token: string;
  port: number;
}

/** Reads a Connect link, or `null` for any other or malformed link. */
export function parseConnectLink(link: { path: string; fragment: string }): ConnectRequest | null {
  if (link.path.replace(/\/+$/, "") !== "/connect") return null;
  const fields = new URLSearchParams(link.fragment);
  const token = fields.get("token") ?? "";
  const port = fields.get("port") ?? "";
  if (!tokenSubprotocol(token) || !/^\d{1,5}$/.test(port)) return null;
  const value = Number(port);
  return value >= 1 && value <= 65535 ? { token: token.trim(), port: value } : null;
}
