//
//  release-notes.test.mjs
//  WolfWave
//
//  Pins release-notes.mjs against the constrained CHANGELOG subset: a flat
//  section renders, and indented / wrapped / `*` lines fail the run instead of
//  degrading into stray paragraphs in the Sparkle dialog. Also covers the
//  GitHub-notes mode (third argument), blockquote stripping, and link hardening.
//
//  Run: node --test scripts/release-notes.test.mjs
//

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

const script = fileURLToPath(new URL("./release-notes.mjs", import.meta.url));

/// Reads a file the script may not have written; null when it is absent.
function readIfPresent(path) {
  try {
    return readFileSync(path, "utf8");
  } catch {
    return null;
  }
}

/// Runs the script against a fixture CHANGELOG. With `githubNotes`, passes the
/// third argument and returns the Markdown it wrote as `notes`.
function run(changelog, version = "9.9.9", { githubNotes = false } = {}) {
  const dir = mkdtempSync(join(tmpdir(), "release-notes-"));
  try {
    const changelogPath = join(dir, "CHANGELOG.md");
    const outPath = join(dir, "out.html");
    const notesPath = join(dir, "notes.md");
    writeFileSync(changelogPath, changelog, "utf8");
    const args = githubNotes ? [script, version, outPath, notesPath] : [script, version, outPath];
    const result = spawnSync("node", args, {
      env: { ...process.env, CHANGELOG_PATH: changelogPath },
      encoding: "utf8",
    });
    return {
      status: result.status,
      stderr: result.stderr,
      html: readIfPresent(outPath),
      notes: readIfPresent(notesPath),
    };
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

const flat = `# Changelog

## [9.9.9] - Unreleased

### Added

- A **bold** feature with \`code\`
- Another one

### Developer

> Contributor only.

- Internal detail

## [9.9.8] - 2026-01-01

### Fixed

- Old
`;

test("flat section renders bullets and drops the Developer block", () => {
  const { status, html } = run(flat);
  assert.equal(status, 0);
  assert.match(html, /<h2>Added<\/h2>/);
  assert.match(html, /<li>A <strong>bold<\/strong> feature with <code>code<\/code><\/li>/);
  assert.doesNotMatch(html, /Internal detail/);
  assert.doesNotMatch(html, /Old/);
});

test("indented sub-bullet exits non-zero", () => {
  const { status, stderr } = run(flat.replace("- Another one", "- Another one\n  - nested"));
  assert.notEqual(status, 0);
  assert.match(stderr, /unsupported CHANGELOG line/);
});

test("wrapped continuation line exits non-zero", () => {
  const { status } = run(flat.replace("- Another one", "- Another one\n  that wraps"));
  assert.notEqual(status, 0);
});

test("asterisk bullet exits non-zero", () => {
  const { status } = run(flat.replace("- Another one", "* Another one"));
  assert.notEqual(status, 0);
});

test("indented lines inside the stripped Developer block do not fail", () => {
  const { status } = run(flat.replace("- Internal detail", "- Internal detail\n  - nested"));
  assert.equal(status, 0);
});

test("the real CHANGELOG's newest section renders", () => {
  const changelog = readFileSync(new URL("../CHANGELOG.md", import.meta.url), "utf8");
  const version = changelog.match(/^## \[(\d+\.\d+\.\d+)\]/m)[1];
  const { status, html } = run(changelog, version);
  assert.equal(status, 0);
  // Every bold heading closed: a literal ** would show in Sparkle's dialog.
  assert.ok(!html.includes("**"), "rendered notes contain a literal **");
});

test("bold can wrap a code span or a link", () => {
  const changelog = flat.replace(
    "- Another one",
    "- **Use `!song` now.** Then more\n- **See [the guide](https://example.com/a_b) first.** Done",
  );
  const { status, html } = run(changelog);
  assert.equal(status, 0);
  assert.ok(html.includes("<strong>Use <code>!song</code> now.</strong> Then more"), html);
  assert.ok(
    html.includes('<strong>See <a href="https://example.com/a_b">the guide</a> first.</strong> Done'),
    html,
  );
  assert.ok(!html.includes("**"));
});

test("a private-use character in a line fails the run", () => {
  const { status } = run(flat.replace("- Another one", "- Another \u{E000}0\u{E001} one"));
  assert.notEqual(status, 0);
});

test("the in-app footer links to the canonical public changelog", () => {
  const { html } = run(flat);
  assert.match(html, /<a href="https:\/\/wolfwave\.mrdemonwolf\.dev\/changelog">/);
  assert.doesNotMatch(html, /\/docs\/changelog/);
});

const withNote = flat.replace(
  "### Added",
  "> The next release. These changes ship on the Nightly channel until 9.9.9 is tagged.\n\n### Added"
);

test("the Unreleased blockquote never reaches the in-app notes", () => {
  const { status, html } = run(withNote);
  assert.equal(status, 0);
  assert.doesNotMatch(html, /next release/);
  assert.doesNotMatch(html, /<blockquote>/);
});

test("GitHub notes mode writes the user-facing section as Markdown", () => {
  const { status, html, notes } = run(withNote, "9.9.9", { githubNotes: true });
  assert.equal(status, 0);
  assert.ok(html, "HTML is still written");
  assert.match(notes, /^### Added\n\n- A \*\*bold\*\* feature with `code`\n- Another one\n$/);
  assert.doesNotMatch(notes, /Developer|Internal detail|Contributor only/);
  assert.doesNotMatch(notes, /next release/);
  assert.doesNotMatch(notes, /^## /m);
  assert.doesNotMatch(notes, /Old/);
});

test("GitHub notes mode fails on a missing section and writes nothing", () => {
  const { status, stderr, html, notes } = run(flat, "9.9.7", { githubNotes: true });
  assert.notEqual(status, 0);
  assert.match(stderr, /no user-facing "## \[9\.9\.7\]" section/);
  assert.equal(html, null);
  assert.equal(notes, null);
});

test("GitHub notes mode fails on a section with only Developer notes", () => {
  const devOnly = "## [9.9.9] - Unreleased\n\n> Note.\n\n### Developer\n\n- Internal detail\n";
  const { status, notes } = run(devOnly, "9.9.9", { githubNotes: true });
  assert.notEqual(status, 0);
  assert.equal(notes, null);
});

test("without the third argument a missing section still writes fallback notes", () => {
  const { status, html } = run(flat, "9.9.7");
  assert.equal(status, 0);
  assert.match(html, /This release is now available/);
});

test("http, https, mailto, and relative links render", () => {
  const links = flat.replace(
    "- Another one",
    "- [a](https://a.test/x) [b](http://b.test) [c](mailto:c@d.test) [d](/docs/settings#deep-links)"
  );
  const { status, html } = run(links);
  assert.equal(status, 0);
  assert.match(html, /<a href="https:\/\/a\.test\/x">a<\/a>/);
  assert.match(html, /<a href="http:\/\/b\.test">b<\/a>/);
  assert.match(html, /<a href="mailto:c@d\.test">c<\/a>/);
  assert.match(html, /<a href="\/docs\/settings#deep-links">d<\/a>/);
});

test("a double quote in a link URL cannot break out of the href", () => {
  const quoted = flat.replace("- Another one", '- [x](https://a.test" onmouseover="alert(1))');
  const { status, html } = run(quoted);
  assert.equal(status, 0);
  assert.match(html, /<a href="https:\/\/a\.test&quot; onmouseover=&quot;alert\(1">/);
  assert.doesNotMatch(html, /onmouseover="/);
});

for (const href of ["javascript:alert(1)", "JavaScript:alert(1)", "java\tscript:alert(1)", "data:text/html,x"]) {
  test(`a ${JSON.stringify(href)} link exits non-zero`, () => {
    const { status, stderr, html } = run(flat.replace("- Another one", `- [x](${href})`));
    assert.notEqual(status, 0);
    assert.match(stderr, /unsupported link scheme/);
    assert.equal(html, null);
  });
}
