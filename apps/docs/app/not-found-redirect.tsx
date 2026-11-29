"use client";

import { useEffect } from "react";
import { basePath } from "@/lib/site";

/**
 * Old docs slugs that were merged away in the 2026-08 docs restructure, mapped
 * to their new homes. GitHub Pages serves the exported 404.html at the original
 * URL, so this client effect can forward a stale link before the visitor reads
 * the not-found copy.
 */
const MOVED: Record<string, string> = {
  "/docs/usage": "/docs/features",
  "/docs/getting-started": "/docs/development",
  "/docs/appearance": "/docs/settings",
};

/**
 * The site used to be served under this project path. It now lives at the
 * domain root, so a link that still carries the prefix lands on the 404 page.
 */
const LEGACY_BASE = "/wolfwave";

/** `pathname` without `prefix`, or null when `prefix` is not a whole leading segment. */
function stripPrefix(pathname: string, prefix: string): string | null {
  if (!prefix) return null;
  if (pathname === prefix) return "/";
  return pathname.startsWith(`${prefix}/`) ? pathname.slice(prefix.length) : null;
}

/**
 * Where a missed URL should go, or null to leave the 404 page showing. Pure so
 * it can be reasoned about (and tested) without a browser.
 *
 * - A moved docs slug goes to its new page, with or without the old prefix.
 * - Any other URL under the old `/wolfwave` prefix goes to the same path at
 *   the current base, where it either exists or shows this page once more
 *   (the prefix is gone by then, so it cannot loop).
 * - Everything else is a real 404.
 *
 * `base` is the deployment base path (`""` on the custom domain). When the
 * site is deployed under `/wolfwave` again, that prefix is the live base, not
 * a legacy one, and is never stripped twice.
 */
export function resolveMovedPath(pathname: string, base: string): string | null {
  const underBase = stripPrefix(pathname, base);
  const underLegacy = base === LEGACY_BASE ? null : stripPrefix(pathname, LEGACY_BASE);
  const route = underBase ?? underLegacy ?? pathname;
  if (!route.startsWith("/") || route.startsWith("//") || route.includes("\\")) return null;
  const path = route.replace(/\/index\.html$/, "").replace(/\/+$/, "");

  const moved = Object.hasOwn(MOVED, path) ? MOVED[path] : undefined;
  if (moved) return `${base}${moved}/`;
  if (underBase === null && underLegacy !== null) {
    // Pages are served with a trailing slash; a file (`/icon.png`) is not.
    const isFile = /\.[a-z0-9]+$/i.test(path);
    return `${base}${path}${isFile ? "" : "/"}`;
  }
  return null;
}

/**
 * Renders nothing; on mount, forwards a moved docs URL (keeping the query and
 * hash) to its new location. Unknown paths are left alone so the 404 page shows.
 */
export function NotFoundRedirect() {
  useEffect(() => {
    const { pathname, search, hash } = window.location;
    const target = resolveMovedPath(pathname, basePath);
    if (target) window.location.replace(`${target}${search}${hash}`);
  }, []);

  return null;
}
