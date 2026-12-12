# HistoryStatsSettingsView

**File:** [`apps/native/WolfWave/Views/HistoryStats/HistoryStatsSettingsView.swift`](../../apps/native/WolfWave/Views/HistoryStats/HistoryStatsSettingsView.swift)

Its cards live in two extension files with their own entries: [`+Dashboard`](history-stats-settings-view-dashboard.md) (toggles, summary, top track, leaderboard, recent plays) and [`+Management`](history-stats-settings-view-management.md) (`!stats`, retention, Monthly Wrap, danger zone). Pane state stays in this file.

## Purpose

Owns the complete History & Stats settings pane: opt-in tracking, summary cards, recent plays, charts, the `!stats` command, retention, Monthly Wrap, and destructive history controls.

## API

```swift
HistoryStatsSettingsView(
    openTwitchSettings: () -> Void = {},
    reconnectTwitch: (@MainActor () -> Void)? = nil
)

// Retention footnote helpers
var effectiveRetentionDays: Int
nonisolated static func retentionFootnote(days: Int) -> String
```

| Param | Type | Notes |
|---|---|---|
| `openTwitchSettings` | `() -> Void` | Passed to the `!stats` card's `TwitchConnectionNotice` as `onConnect`, so the never-connected hint offers "Open Twitch Settings" (identifier `statsOpenTwitchSettingsButton`). There is no separate link. |
| `reconnectTwitch` | `(@MainActor () -> Void)?` | Passed to the same notice as `onReconnect`, so an expired sign-in shows a "Reconnect with Twitch" button. `nil` (previews) leaves the expired state as a plain note. |

## Tokens used

- `DSFont.Size.body` and the shared heading modifiers provide the pane's type hierarchy.
- `DSSpace` values flow through shared components; pane-level spacing and padding use `AppConstants.SettingsUI`.
- `DSColor.success`, `.warning`, `.error`, `.info`, and `.neutral` carry status state through shared chips and callouts.
- `DSDimension.HistoryStats` sizes the charts through `WeekChartCard` and `HourChartCard`.

## Anatomy

```mermaid
flowchart TD
  Pane[HistoryStatsSettingsView] --> Intro[Private, on-device explanation; title in window toolbar]
  Pane --> Toggles[Listening History + Stats toggles]
  Pane --> Explainer[First-run explainer: History off only]
  Pane --> Dashboard[Summary, top track, charts, leaderboards]
  Pane --> Recent[Recent plays: History on only]
  Pane --> Command[!stats command settings]
  Pane --> Manage[Retention + Monthly Wrap]
  Pane --> Danger[Clear history]
```

## Accessibility

- The window toolbar names the pane; the on-device privacy explanation is the first item in its scroll column.
- Toggle rows provide explicit labels and stable accessibility identifiers.
- Loading data keeps the dashboard footprint with skeleton placeholders instead of shifting focus targets.
- Destructive clearing requires a confirmation alert and exposes a dedicated confirm-button identifier.
- Shortening retention confirms first with the service-computed `RetentionImpact`: the expired plays plus any All time and Top totals the new window deletes, so leaving Forever never drops them unasked.
- The layout collapses through `ResponsiveRow`, preserving the same top-to-bottom reading order at narrow widths.
- With History off the pane shows one call to action, the first-run explainer's **Turn On History** button. The Recently played card appears only once History is on, so the off state doesn't repeat "turn it on".
- The retention footnote reads `effectiveRetentionDays`, the same snapped value the picker shows, through `retentionFootnote(days:)`: "Plays are kept until you clear them." at Forever, "Plays older than N days clear automatically." otherwise.

## Do / Don't

- ✅ Keep History as the parent capability; turning it off must also disable dependent Stats features.
- ✅ Route reusable rows, cards, banners, and charts through the shared components already used here.
- ❌ Don't read or write listening-history state from a second settings surface; this pane owns the user-facing controls.
- ❌ Don't bypass the Twitch readiness gate for `!stats`; enabled UI without a working chat connection is misleading.

## Example

```swift
HistoryStatsSettingsView {
    selectedSection = .twitch
}
```
