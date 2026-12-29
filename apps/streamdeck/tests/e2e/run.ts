/**
 * Builds the plugin and the E2E suite into a temp folder and runs the suite
 * under Node.
 *
 * Not `bun test`: Bun replaces the `ws` package with its own server, and the
 * version CI pins drops frames and hangs on close there. Node is also what
 * Stream Deck runs the plugin on. The temp copy keeps the suite away from the
 * plugin folder, which a developer's Stream Deck app may be running.
 *
 * Run: bun run test:e2e
 */

import { cpSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const ROOT = join(import.meta.dir, "..", "..");
const PLUGIN = "com.mrdemonwolf.wolfwave.sdPlugin";
const temp = mkdtempSync(join(tmpdir(), "wolfwave-streamdeck-e2e-"));

function run(command: string[], env: Record<string, string> = {}): number {
  return Bun.spawnSync(command, {
    cwd: ROOT,
    env: { ...process.env, ...env },
    stdio: ["ignore", "inherit", "inherit"],
  }).exitCode ?? 1;
}

let exitCode = 1;
try {
  const pluginDir = join(temp, PLUGIN);
  for (const entry of ["manifest.json", "imgs", "ui"]) {
    cpSync(join(ROOT, PLUGIN, entry), join(pluginDir, entry), { recursive: true });
  }
  const suite = join(temp, "plugin.e2e.mjs");
  exitCode =
    run([process.execPath, "run", "build.ts", "--out", join(pluginDir, "bin")]) ||
    run([process.execPath, "build", "tests/e2e/plugin.e2e.ts", "--target=node", "--format=esm", `--outfile=${suite}`]) ||
    run(["node", "--test", "--test-reporter=spec", suite], { WOLFWAVE_E2E_PLUGIN_DIR: pluginDir });
} finally {
  rmSync(temp, { recursive: true, force: true });
}
process.exit(exitCode);
