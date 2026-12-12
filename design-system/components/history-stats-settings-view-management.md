# HistoryStatsSettingsView+Management

**File:** [`apps/native/WolfWave/Views/HistoryStats/HistoryStatsSettingsView+Management.swift`](../../apps/native/WolfWave/Views/HistoryStats/HistoryStatsSettingsView+Management.swift)

## Purpose

The settings half of [`HistoryStatsSettingsView`](history-stats-settings-view.md), split into its own file so the pane stays under the SwiftLint size limits. It is an extension of the pane, not a standalone component: the `!stats` command card, retention, the Monthly Wrap action, the first-run explainer, the danger zone, and the handlers that keep Stats dependent on History.

## API

```swift
extension HistoryStatsSettingsView {
    var statsCommandCard: some View
    var retentionCard: some View
    var actionsCard: some View
    var firstRunExplainer: some View
    var dangerCard: some View
    static let firstRunExplainerBody: String
    func handleHistoryChange(_ enabled: Bool)
    func handleStatsChange(_ enabled: Bool)
}
```

| Member | Notes |
|---|---|
| `statsCommandCard` | `!stats` toggle, cooldowns, aliases, window, parts, and a live reply preview, gated on Twitch readiness through `TwitchConnectionNotice` (`onReconnect` when expired, `onConnect` "Open Twitch Settings" when never connected). |
| `retentionCard` | How long plays are kept; shortening it confirms first. The footnote follows the picker's snapped value (`retentionFootnote(days:)`), so Forever says plays are kept until cleared. |
| `actionsCard` | Opens the Monthly Wrap sheet. |
| `firstRunExplainer` | Shown while History is off. Its body (`firstRunExplainerBody`) says the button turns on History and that Stats & Charts is the separate next step. The **Turn On History** button uses a neutral `power` glyph and turns on History only. |
| `dangerCard` | Clears all history behind a confirmation. Its red "Danger Zone" header is combined and carries the `.isHeader` trait, matching Advanced. |
| `handleHistoryChange` / `handleStatsChange` | Turning History off also turns Stats off. |

## Tokens used

- `DSFont.Size.xs`, `.body`, `.md` for helper text and card copy.
- `DSSpace.s1` through `.s6` for row and card spacing.
- `DSColor.error` for the danger zone.

## Anatomy

```mermaid
flowchart TD
  Manage[HistoryStatsSettingsView+Management] --> Stats[statsCommandCard]
  Stats --> Window[Window picker]
  Stats --> Parts[Parts toggles]
  Stats --> Preview[Reply preview]
  Manage --> Retention[retentionCard]
  Manage --> Actions[actionsCard: Monthly Wrap]
  Manage --> Explainer[firstRunExplainer]
  Manage --> Danger[dangerCard]
```

## Accessibility

- Controls carry stable identifiers: `statsCommandWindow`, `statsPart.<part>`, `statsCommandPreview`, `historyRetentionDays`, `turnOnHistoryButton`, and `statsOpenTwitchSettingsButton` (passed to `TwitchConnectionNotice` as `connectAccessibilityIdentifier`).
- The Danger Zone header is a heading in the VoiceOver rotor.
- The parts toggles refuse to turn off the last part and say "Keep at least one." instead.
- Clearing history goes through `DestructiveButton` and a confirmation alert.

## Do / Don't

- ✅ Keep History as the parent capability: route toggle changes through `handleHistoryChange` / `handleStatsChange`.
- ✅ Keep the explainer's copy true to its button: it turns on History, not Stats & Charts.
- ❌ Don't add a second "Open Twitch settings" link beside the notice; the notice owns that action.
- ❌ Don't add stored properties here; Swift extensions can't hold them, so pane state stays in `HistoryStatsSettingsView.swift`.

## Example

```swift
// Inside HistoryStatsSettingsView.unifiedLayout
if historyEnabled, statsEnabled {
    statsCommandCard
        .deepLinkSection("stats-command")
}
```
