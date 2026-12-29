/**
 * Packs the plugin into the WolfWave app bundle, where Settings → Stream Deck →
 * Install Plugin opens it.
 *
 * The output is gitignored: `make build`, the test targets, and the
 * `setup-native-build` action all run this first, and `codesign-app.sh` refuses
 * to sign a Release build that is missing it.
 *
 * The packed version is WolfWave's own version plus the commit count, so every
 * app update carries a higher plugin version than the one before. The manifest
 * in the repo is left alone: this works on a staged copy.
 *
 * Run: bun run --filter streamdeck pack:app
 */

import { cpSync, mkdtempSync, readFileSync, renameSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const ROOT = join(import.meta.dir, "..");
const NATIVE = join(ROOT, "..", "native");
const PLUGIN = "com.mrdemonwolf.wolfwave";
const OUTPUT = join(NATIVE, "WolfWave", "Resources", "WolfWave.streamDeckPlugin");

function run(command: string[], capture = false): string {
  const result = Bun.spawnSync(command, { cwd: ROOT, stdout: capture ? "pipe" : "ignore", stderr: "pipe" });
  if (result.exitCode !== 0) throw new Error(`${command.join(" ")} failed:\n${result.stderr.toString()}`);
  return capture ? (result.stdout?.toString().trim() ?? "") : "";
}

const project = readFileSync(join(NATIVE, "WolfWave.xcodeproj", "project.pbxproj"), "utf8");
const marketing = /MARKETING_VERSION = (\d+\.\d+\.\d+);/.exec(project)?.[1];
if (!marketing) throw new Error("No MARKETING_VERSION in project.pbxproj");
const version = `${marketing}.${run(["git", "rev-list", "--count", "HEAD"], true)}`;

const temp = mkdtempSync(join(tmpdir(), "wolfwave-streamdeck-pack-"));
try {
  const staged = join(temp, `${PLUGIN}.sdPlugin`);
  for (const entry of ["manifest.json", "imgs", "ui"]) {
    cpSync(join(ROOT, `${PLUGIN}.sdPlugin`, entry), join(staged, entry), { recursive: true });
  }
  run([process.execPath, "run", "build.ts", "--out", join(staged, "bin")]);
  run([process.execPath, "x", "streamdeck", "pack", staged, "--version", version, "--output", temp, "--force", "--no-update-check", "--no-file-list"]);
  // Staged beside the target first, so an interrupted copy never leaves a half-written plugin.
  cpSync(join(temp, `${PLUGIN}.streamDeckPlugin`), `${OUTPUT}.tmp`);
  renameSync(`${OUTPUT}.tmp`, OUTPUT);
  console.log(`streamdeck: packed plugin ${version} into the app's Resources`);
} finally {
  rmSync(temp, { recursive: true, force: true });
}
