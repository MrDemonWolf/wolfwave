# WolfWave - Apple Music for Streamers

WolfWave is a free, open-source Mac menu bar app. Take song requests
from Twitch chat, show the current track in OBS and share album art on
Discord while the Music app handles playback.

[See how `!song` works](https://wolfwave.mrdemonwolf.dev/) with a sample track.

[Download for Mac](https://wolfwave.mrdemonwolf.dev/download/) ·
[Get started](#getting-started) · [Chat commands](#usage)

This guide covers `main`. Some features are available in
[Nightly](https://wolfwave.mrdemonwolf.dev/docs/nightly/) before they
reach the [stable release](https://github.com/MrDemonWolf/WolfWave/releases/latest).

## Features

### Twitch and Song Requests

- **Twitch chat.** Viewers can ask what's playing with `!song` or
  request a track with `!sr`. Use a title, an Apple Music link, or a
  Spotify or YouTube link that WolfWave can match on Apple Music.
- **Channel points and Bits.** Enable either on eligible channels.
  A channel-point request stays pending until playback. If you decline
  it, the viewer gets their points back.
- **Queue controls.** Reorder requests, block songs or artists and
  set a maximum track length. When the queue runs out, switch to
  Apple Music AutoPlay, play a playlist or stop.
- **Require My Approval.** Opt-in. Every request waits in the queue
  until you approve or decline it in the queue window or menu bar.
  Turning approval off leaves held requests in place and blocks duplicates.
- **Hold the queue.** Requests still come in, but nothing plays until
  you resume.

### Discord, OBS and Stream Deck

- **Discord Rich Presence.** Show the song title in the member list
  and album art on your profile with Discord Stable, PTB, or Canary on
  the same Mac, including the Phoenix beta. If the current app and
  Phoenix are both open, WolfWave uses the current app. Friends can
  click the title to open a listening link you enable.
- **OBS browser source.** A now-playing card with five themes
  (`Default`, `Dark`, `Light`, `Glass`, `Neon`) and five layouts
  (`Horizontal`, `Vertical`, `Compact`, `Vinyl`, `Classic`).
- **Queue ticker.** Opt-in `?queueTicker=1` panel showing the next 3
  requests and who asked for them. After the source wakes up, it waits
  for a fresh queue before showing names.
- **Two-PC setups.** An OBS PC on the same network can show the
  overlay with a read-only token.
- **Stream Deck.** Play / Pause, Next Track, Hold / Resume Queue, Approve Next,
  Reject Request, Clear Queue, Block Song, Block Requester, Request
  Audience, Announce Song, Show / Hide Overlay, Now Playing, and Track Time.
- **Hold to confirm.** Hold Clear Queue or Block Requester for about a
  second and release. Switching profiles or disconnecting cancels the hold.
- **Manual install for now.** The plugin is built from
  `apps/streamdeck/`. Follow the [Stream Deck guide](https://wolfwave.mrdemonwolf.dev/docs/streamdeck/)
  to install it and pair it with WolfWave.

### On Your Mac

- **Listening history.** Save plays on this Mac if you want charts
  and a Monthly Wrap. History is off by default.
- **Backup & restore.** Export your settings to a file in Settings >
  Advanced and import them on another Mac. Logins and tokens stay in
  each Mac's Keychain, so you sign in to Twitch once per Mac.
- **Sync with iCloud.** Opt-in, off by default. Mirrors that same
  export between your Macs. History retention stays per Mac. The first
  incoming sync saves a local recovery copy before applying cloud
  settings. If the recovery copy fails, uploads pause too. Sync needs
  a build signed with iCloud access.
- **Menu bar, Dock, or both.** Plus launch at login and Light, Dark,
  or System appearance.
- **Streamer Mode.** Mask your channel name, overlay links and
  tokens in Settings.

## Getting Started

Follow the [installation guide](https://wolfwave.mrdemonwolf.dev/docs/installation/)
on an **Apple Silicon Mac running macOS 26 or later**.

1. [Download the latest DMG](https://wolfwave.mrdemonwolf.dev/download/).
   Open it and drag **WolfWave** to **Applications**.
2. Open **WolfWave** from Applications and start the setup wizard.
3. [Connect the services you use](#first-time-setup), then play a
   track in Music to check the result.

The app is signed with Developer ID and notarized by Apple. DMG
installs update through Sparkle. If you prefer Homebrew, install
the cask with the command below. Update with `brew upgrade --cask wolfwave`.

```bash
brew install --cask mrdemonwolf/den/wolfwave
```

### First-Time Setup

Song requests need an Apple Music subscription and **Sync Library**
in **Music > Settings > General**. You can use the overlay or
Discord without connecting Twitch.

1. **Allow Music access.** Step 2 of the setup wizard asks macOS to
   let WolfWave read the Music app.
2. **Connect Twitch.** In the wizard, or Settings > Twitch. Sign in
   with the code WolfWave shows you. Test the bot with `!song`.
   If a step fails, **Try Again** repeats that step.
3. **Turn on requests.** Settings > Song Requests > Enable Song
   Requests. Add **Require My Approval** if you want to screen them.
4. **Turn on Discord.** Enable **Show on Discord** in **Settings > Discord**.
   WolfWave connects when you open the current Discord app, or the Phoenix
   beta when that is the app you have open.
   Use **Show buttons** to control the listening links. Choose whether to
   keep or hide a paused song.
5. **Add the overlay.** Copy the link from **Settings > Stream Widgets**
   into an OBS Browser Source. [Pick a size](#overlay-sizes) below.

## Usage

After signing in to Twitch, confirm your channel and click **Join**.
Play a track, then type `!song` in chat to check the title and artist.
With Song Requests enabled, try `!sr Howl at the Moon`.

Muting the bot stops chat replies. Channel-point and Bits requests
still work.

### Viewer Commands

| Command                                | What it does                               |
| -------------------------------------- | ------------------------------------------ |
| `!song` `!currentsong` `!nowplaying`   | Show the current track                     |
| `!last` `!lastsong` `!prevsong`        | Show the previous track                    |
| `!sr <song>` `!request` `!songrequest` | Request a song by name or link             |
| `!queue` `!songlist` `!requests`       | Show the queue                             |
| `!myqueue` `!mysongs`                  | Show your waiting requests                 |
| `!wrongsong`                           | Remove your latest unplayed request        |
| `!voteskip` `!vs`                      | Vote to skip when voting is enabled        |
| `!playlist`                            | Get the request playlist link if available |
| `!stats` `!musicstats`                 | Show the streamer's listening stats        |
| `!wolfwave`                            | Explain WolfWave                           |

### Mod and Broadcaster Commands

| Command                     | What it does                                   |
| --------------------------- | ---------------------------------------------- |
| `!skip` `!next`             | Skip the current request                       |
| `!hold` `!resume` `!unhold` | Hold or resume playback of requests            |
| `!removesong 3`             | Remove the third song in the queue             |
| `!removesong @name`         | Remove one viewer's waiting songs              |
| `!clearqueue` `!cq`         | Clear requests and the shared request playlist |

Clearing the queue keeps songs in your Music library. See
[Bot Commands](https://wolfwave.mrdemonwolf.dev/docs/bot-commands/)
for permissions, defaults, custom commands and cooldowns.

### Overlay Sizes

| Layout     | Recommended OBS canvas |
| ---------- | ---------------------: |
| Horizontal |              532 x 132 |
| Vertical   |              252 x 312 |
| Compact    |               382 x 88 |
| Vinyl      |              292 x 332 |
| Classic    |              472 x 144 |

Sizes include transparent padding. Use the local link on the same
Mac. For a second computer, use the LAN link on a trusted network.
Keep both links private. See the
[OBS guide](https://wolfwave.mrdemonwolf.dev/docs/obs-overlay/).

### Docs

Search the [WolfWave docs](https://wolfwave.mrdemonwolf.dev/docs/)
for a command like `!song` or a guide like **Stream Deck**.

[Settings](https://wolfwave.mrdemonwolf.dev/docs/settings/) ·
[Troubleshooting](https://wolfwave.mrdemonwolf.dev/docs/troubleshooting/) ·
[FAQ](https://wolfwave.mrdemonwolf.dev/docs/faq/) ·
[Release notes](https://wolfwave.mrdemonwolf.dev/changelog/)

## Tech Stack

| Layer        | Technology                                      |
| ------------ | ----------------------------------------------- |
| macOS        | Swift 6, SwiftUI, AppKit, Keychain, Sparkle     |
| Music        | ScriptingBridge, AppleScript, MusicKit          |
| Chat         | Twitch EventSub and Helix, Discord IPC          |
| Integrations | WebSockets, TypeScript, Elgato Stream Deck SDK  |
| Website      | Next.js, Fumadocs, Tailwind CSS                 |
| Tooling      | Bun workspaces, Turborepo, Remotion             |
| Tests        | XCTest, Swift Testing, XCUITest, Bun            |

## Development

### Prerequisites

- macOS 26 or later on Apple Silicon
- Xcode 26 or later with Command Line Tools and Swift 6
- [Bun](https://bun.sh/) pinned to the version in [package.json](package.json)
- SwiftLint for the native lint checks

### Setup

1. Clone the repository and install the workspaces.

   ```bash
   git clone https://github.com/MrDemonWolf/WolfWave.git
   cd WolfWave
   bunx bun@1.3.11 install --frozen-lockfile
   ```

2. Create your local configuration in a fresh checkout.

   ```bash
   cp apps/native/WolfWave/Config.xcconfig.example apps/native/WolfWave/Config.xcconfig
   ```

3. Fill in `TWITCH_CLIENT_ID` from the
   [Twitch console](https://dev.twitch.tv/console/apps) and
   `DISCORD_CLIENT_ID` from the
   [Discord portal](https://discord.com/developers/applications).
   Keep `Config.xcconfig` out of Git.
4. Build the Debug app.

   ```bash
   make build
   ```

### Development Scripts

- `make open-xcode` opens the native project.
- `make test` runs the hosted native tests. `make test-ui` launches
  the app for the UI suite.
- `bun run --filter docs dev` starts the docs site.
- `bun run --filter docs build` exports the site. Run
  `bun run --filter docs test` afterward to check the exported HTML.
- `bun run --filter widget build` rebuilds the bundled OBS overlay.
  `bun run --filter widget test` checks rendering and reconnects.
- `bun run --filter streamdeck test` checks the plugin.
  `bun run --filter streamdeck pack` creates an installable package.
- `bun run --filter wolfwave-announcement studio` opens Remotion Studio.
- `bun run tokens` regenerates design tokens. `make check-drift`
  checks generated files against the repository.

### Code Quality

- Run `make lint lint-crash-safety lint-headers lint-sync` for
  SwiftLint, crash safety, headers and source consistency.
- Run `bun run ds:test`, `bun run ds:lint` and `bun run ds:schema`
  when changing the [design system](https://wolfwave.mrdemonwolf.dev/design-system/).
- Check the [build guide](https://wolfwave.mrdemonwolf.dev/docs/development/),
  [architecture](https://wolfwave.mrdemonwolf.dev/docs/architecture/) and
  [release entitlements](https://wolfwave.mrdemonwolf.dev/docs/security/#entitlements).

The [overlay feed](https://wolfwave.mrdemonwolf.dev/docs/widget/)
uses a read-only token on `ws://localhost:8765` by default. The
[Stream Deck control API](apps/native/docs/streamdeck-control-api.md)
uses a separate token and only accepts commands from this Mac.
[Settings links](https://wolfwave.mrdemonwolf.dev/docs/settings/#deep-links)
open a specific pane with `wolfwave://settings/<pane>/<section>`.

## Project Structure

```text
wolfwave/
├── apps/
│   ├── native/       # macOS app, Xcode project, tests and protocols
│   ├── docs/         # Landing page and documentation
│   ├── widget/       # OBS overlay source
│   ├── streamdeck/   # Stream Deck plugin
│   └── marketing/    # Remotion projects
├── assets/           # Logos and artwork
├── design-system/    # Design tokens and component catalog
├── docs/             # Engineering standards
├── scripts/          # Build, release and lint tools
├── Makefile          # Native targets
├── package.json      # Bun workspaces
└── turbo.json        # Workspace tasks
```

## License

[![GitHub license](https://img.shields.io/github/license/mrdemonwolf/wolfwave.svg?style=for-the-badge&logo=github)](https://github.com/MrDemonWolf/WolfWave/blob/main/LICENSE)

WolfWave is released under the GNU General Public License v3.0
(GPL-3.0).

## Contact

- [Join my server](https://mrdwolf.net/discord) on Discord
- [Report a bug](https://github.com/MrDemonWolf/WolfWave/issues)
- [Contributing](CONTRIBUTING.md) · [Code of conduct](CODE_OF_CONDUCT.md)
- [Report a security issue](.github/SECURITY.md)

---

Made with love by [MrDemonWolf, Inc.](https://www.mrdemonwolf.com)
