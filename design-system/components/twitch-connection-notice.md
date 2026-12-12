# TwitchConnectionNotice

**File:** [`apps/native/WolfWave/Views/Shared/TwitchConnectionNotice.swift`](../../apps/native/WolfWave/Views/Shared/TwitchConnectionNotice.swift)

## Purpose
Inline gate notice shown when a pane's feature depends on a live Twitch connection. It maps the two Twitch auth flags `(isConnected, reauthNeeded)` to one of three outcomes: an **expired** sign-in renders an orange `.warning` banner, a never-**disconnected** state renders a quiet [`HintRow`](hint-row.md) with a lock glyph, and a connected-and-valid state renders nothing. Centralizes the style/icon/copy split that the Twitch pane's Bot Commands card and the Song Requests pane each hand-rolled (and that had drifted: Song Requests showed the calm "connect" info note even when the sign-in had actually expired).

An expired sign-in is an error the user can fix, so when the caller passes `onReconnect` it renders as an [`ErrorCallout`](error-callout.md) (`twitch.signInExpired`, title "Twitch sign-in expired", one "Reconnect with Twitch" button). Without a handler there is nothing to press, so it stays a plain [`CalloutBanner`](callout-banner.md) note. Every shipping call site (Twitch Bot Commands, Custom Commands, Song Requests, and the History & Stats `!stats` card) passes `SettingsView.reconnectTwitch`, which jumps to the Twitch pane's account card (where the device code renders) and starts the sign-in. The disconnected state is a prerequisite, not an error, so it is a `.secondary` lock `HintRow` with no wash: it never stacks a second washed box under a pane's error banners, and every lock or prerequisite note in Settings reads the same. When the caller passes `onConnect` (a pane outside Twitch), an **Open Twitch Settings** link (`.buttonStyle(.link)`, accent text) sits under the hint so the note is never a dead end. Inside the Twitch pane, leave `onConnect` nil: the sign-in button is already on screen.

## API
```swift
TwitchConnectionNotice(
    isConnected: viewModel.channelConnected,
    reauthNeeded: viewModel.reauthNeeded,
    expiredMessage: "Chat commands are paused until you reconnect.",
    disconnectedMessage: "Connect with Twitch above to let people use these chat commands.",
    onReconnect: reconnectTwitch,
    onConnect: nil, // inside the Twitch pane the sign-in is already on screen
    connectAccessibilityIdentifier: "twitchNoticeOpenSettingsButton"
)
```

| Param | Type | Default | Notes |
|---|---|---|---|
| `isConnected` | `Bool` | (required) | Whether Twitch chat is currently connected. |
| `reauthNeeded` | `Bool` | (required) | Whether the stored token expired. Wins over `isConnected` (expired → warning). |
| `expiredMessage` | `String` | (required) | Copy for the orange warning. Keep it feature-specific ("…song requests" vs "…chat commands"). |
| `disconnectedMessage` | `String` | (required) | Copy for the lock `HintRow` (11pt `.secondary`). |
| `onReconnect` | `(@MainActor () -> Void)?` | `nil` | Starts the Twitch reconnect. When set, the expired state becomes an `ErrorCallout` with a "Reconnect with Twitch" button. The title already says the sign-in expired, so word `expiredMessage` as what stopped working. |
| `onConnect` | `(@MainActor () -> Void)?` | `nil` | Opens the Twitch settings pane. When set, the disconnected state adds an "Open Twitch Settings" link-style button under the hint. Leave `nil` inside the Twitch pane. |
| `connectAccessibilityIdentifier` | `String` | `"twitchNoticeOpenSettingsButton"` (`defaultConnectIdentifier`) | UI-test identifier for that button. Pass your own when a pane shows more than one notice. |

### State resolution

| `reauthNeeded` | `isConnected` | `State` | Rendered |
|---|---|---|---|
| `true` | any | `.expired` | `onReconnect` set: `ErrorCallout(error: expiredError(message: expiredMessage))`. Otherwise `CalloutBanner(expiredMessage, style: .warning)` |
| `false` | `false` | `.disconnected` | `HintRow(disconnectedMessage, systemImage: "lock.fill")`, plus an "Open Twitch Settings" link-style button when `onConnect` is set |
| `false` | `true` | `.ready` | `EmptyView` |

`State.resolve(isConnected:reauthNeeded:)` and `expiredError(message:)` are pure, `nonisolated` static functions, unit-tested by `TwitchConnectionNoticeTests` (which also checks that a reconnect handler adds the action row, that `onConnect` adds the button row to the disconnected state and leaves the expired state alone, and the button's default identifier and title).

## Tokens used
The expired state inherits [`CalloutBanner`](callout-banner.md) and, when actionable, [`ErrorCallout`](error-callout.md): `DSColor.warning`, `DSFont.Size.body` / `.sm`, `DSSpace.s1` / `s2` / `s3` / `s4`, `AppConstants.SettingsUI.cardCornerRadius`. The disconnected state inherits [`HintRow`](hint-row.md) (`DSFont.Size.sm`, `.secondary`, `DSSpace.s1`) and adds only:

- `DSSpace.s1h` (6): gap between the hint and the "Open Twitch Settings" button
- `DSFont.Size.sm` (11) medium: the button label, matching the hint's size

## Anatomy
```mermaid
graph LR
  Resolve["State.resolve(isConnected, reauthNeeded)"] --> Expired[".expired"]
  Expired -->|onReconnect set| Callout["ErrorCallout twitch.signInExpired + Reconnect with Twitch"]
  Expired -->|no handler| Note["CalloutBanner .warning"]
  Resolve --> Disconnected[".disconnected"]
  Disconnected --> Hint["HintRow lock.fill"]
  Disconnected -->|onConnect set| Open["Button Open Twitch Settings (link style)"]
  Resolve --> Ready[".ready → EmptyView"]
```

## Accessibility
- The plain expired note inherits `CalloutBanner`'s combined VoiceOver element; the copy carries the meaning, the tint is decorative.
- The disconnected hint inherits `HintRow`'s combined element (lock glyph hidden). The "Open Twitch Settings" button is a separate element with hint "Opens the Twitch pane, where you sign in" and identifier `connectAccessibilityIdentifier`.
- The actionable expired state inherits `ErrorCallout`'s `.contain` element: label "Twitch sign-in expired. <expiredMessage>", identifier `errorCallout.twitch.signInExpired`, button `errorCallout.twitch.signInExpired.action.reconnectTwitch`.
- Both messages should name the feature and the fix ("Reconnect…") so the banner is actionable without sighted context.

## Do / Don't
- ✅ Use it anywhere a feature is gated on Twitch being connected, so the expired-vs-disconnected wording and color stay consistent across panes.
- ✅ Word `expiredMessage` / `disconnectedMessage` for the specific feature and point the user at where to reconnect.
- ✅ Pass `onReconnect` wherever the pane can start the reconnect, so the fix is one click instead of a hunt.
- ✅ Pass `onConnect` from panes outside Twitch (Song Requests, History & Stats) so the never-connected note leads somewhere.
- ❌ Don't pass `onConnect` inside the Twitch pane. The button would point at the pane the user is already on.
- ❌ Don't re-derive the style from `reauthNeeded` at the call site. Let the component own the split.
- ❌ Don't render it inside a conditional that also checks readiness. It already returns `EmptyView` when ready.

## Example
```swift
TwitchConnectionNotice(
    isConnected: isTwitchConnected,
    reauthNeeded: twitchReauthNeeded,
    expiredMessage: "Song requests are paused until you reconnect.",
    disconnectedMessage: "Connect with Twitch to enable song requests.",
    onReconnect: reconnectTwitch,
    onConnect: openTwitchSettings
)
```
