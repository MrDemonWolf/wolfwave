# ToggleSettingRow

**File:** [`apps/native/WolfWave/Views/Shared/ToggleSettingRow.swift`](../../apps/native/WolfWave/Views/Shared/ToggleSettingRow.swift)

## Purpose
Title + subtitle + native macOS switch in a single horizontal row, used everywhere a setting is "off/on" with explanatory text.

## API
```swift
ToggleSettingRow(
    title: "Enable Feature",
    subtitle: "A short description of what this does",
    isOn: $isOn,
    accessibilityIdentifier: "featureToggle"
)
```

| Param | Type | Notes |
|---|---|---|
| `title` | `String` | 13pt medium. Action verb preferred ("Enable …", "Show …"). Also the default VoiceOver label. |
| `subtitle` | `String` | 11pt secondary. Wraps vertically without truncation. |
| `isOn` | `Binding<Bool>` | Two-way state binding. |
| `controlSize` | `ControlSize` | Default `.regular`. Compact surfaces can explicitly use `.small`. |
| `isDisabled` | `Bool` | Uses native disabled appearance and prevents interaction. |
| `accessibilityLabel` | `String?` | Optional. Defaults to `title`, so the spoken name is the visible name (WCAG 2.5.3; Voice Control "click <title>" works). Pass one only when it adds context *and still contains the visible title*. |
| `accessibilityIdentifier` | `String` | Required. For UI tests. |
| `accessibilityHint` | `String?` | Optional. Explains the consequence ("Reconnects Twitch chat."). |
| `onChange` | `((Bool) -> Void)?` | Side-effect on toggle (e.g. start/stop a service). Binding still updates. |
| `status` | `StatusChip.Descriptor?` | Optional live state for what the switch controls (connected, listening, failed). Drawn as a `StatusChip` beside the switch, on the same row; below `DSDimension.Settings.inlineActionsMinWidth` (480) `ViewThatFits` moves it under the text so the title never wraps into a column. Read by VoiceOver as part of the switch's value. `nil` draws nothing. |
| `statusLabels` | `[String]` | Every label `status` can carry on this row. The chip sizes to the widest, so a state change never resizes it or shifts the row. Default `[]`. |
| `hint` | `String?` | Optional footnote that belongs to this switch, drawn as a `HintRow` under the row, `DSSpace.s1h` below it, on the title's leading edge. `nil` draws nothing. |
| `hintSystemImage` | `String` | The hint's SF Symbol. Default `info.circle.fill`. |

### `SettingRowLabel`
The title-over-subtitle column is an internal `SettingRowLabel(title:subtitle:dimsWhenDisabled:)`, declared in the same file. [`PickerSettingRow`](picker-setting-row.md) reuses it, so switch rows and picker rows share one type pair and one left edge. `subtitle` is optional (`nil` or empty draws the title alone). `dimsWhenDisabled` (default `false`) drops the title one hierarchy step (`.primary` to `.secondary`) under an ancestor `.disabled(true)` and keeps the subtitle at `.secondary`, since it often says why the row is off; the toggle row leaves it off because the native `Toggle` dims its own label.

## Tokens used
- `DSFont.Size.base` (13) / `DSFont.Weight.medium`: title (in `SettingRowLabel`)
- `DSFont.Size.sm` (11): subtitle (`.secondary` foreground)
- `DSSpace.s0` (2): title-to-subtitle spacing
- `DSSpace.s1h` (6): row-to-hint spacing (only with `hint`)
- `DSSpace.s4` (12): gap between the text column and the chip (only with `status`)
- Composes `StatusChip`. See [status-chip.md](status-chip.md)
- Standard macOS `.switch` toggle style (no custom color)

## Anatomy
```mermaid
graph LR
  Row[Native Toggle .switch] --> TextStack[SettingRowLabel: VStack spacing 2]
  TextStack --> Title[Text, base medium]
  TextStack --> Subtitle[Text, sm secondary, wrapping]
  Row --> Switch[Native switch]
  Row -. optional hint .-> Hint[HintRow, s1h below, outside the Toggle]
```

## Accessibility
- VoiceOver reads the label (`accessibilityLabel`, or `title` when omitted) and the value "On" / "Off". "Enabled" / "Disabled" was retired: "Disabled" is what VoiceOver calls an unavailable control, so an off-but-usable switch sounded locked. A dimmed row is announced as dimmed by the system.
- With `status`, the chip's text follows the position ("On, Listening"). It is dropped when it only repeats the position, so an "Off" chip beside an off switch reads "Off" once. `ToggleSettingRow.accessibilityValue(isOn:statusText:)` is the pure, unit-tested source of this string.
- `accessibilityHint` describes the consequence of flipping; set it when the effect is non-obvious. It is only applied when non-nil, so omitting it emits no empty-string hint.
- The visible label belongs to the native toggle. Keyboard focus and VoiceOver use one control.
- Native disabled styling honors both `isDisabled` and an ancestor's `.disabled(...)`.

## Do / Don't
- ✅ Wrap in `.cardStyle()` so multiple rows stack inside a card with proper padding.
- ✅ Use `onChange` for service start/stop side-effects; keep the binding pure UI state.
- ❌ Don't put two toggles in one row. Split into two `ToggleSettingRow`s.
- ❌ Don't pass an `accessibilityLabel` that drops the visible title ("Enable Current Playing Song command" for a row titled "!song Command"). Omit it, or make it contain the title.
- ✅ Next to a picker row, use [`PickerSettingRow`](picker-setting-row.md) so both rows share `SettingRowLabel`.
- ✅ Pass `status` when the switch turns on something with a live state. Don't give the chip its own row above the switch; that costs a line and separates the state from its control.
- ✅ Use `hint` for a footnote about this switch instead of a divider plus a hand-padded `HintRow`. The hint sits outside the native `Toggle`, so it never joins the control's VoiceOver label or click target.
- ✅ Inside a card, separate the row from the next piece (a callout, another control) with `AppConstants.SettingsUI.cardRowSpacing`.
- ✅ Keep descriptions concise; longer text wraps without clipping or separating it from its switch.

## Example
```swift
ToggleSettingRow(
    title: "Discord Rich Presence",
    subtitle: "Show \"Listening to Apple Music\" on your Discord profile.",
    isOn: $discordEnabled,
    accessibilityIdentifier: "discord.toggle",
    onChange: { enabled in discordService.setEnabled(enabled) }
)
.cardStyle()
```
