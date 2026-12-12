# PickerSettingRow

**File:** [`apps/native/WolfWave/Views/Shared/PickerSettingRow.swift`](../../apps/native/WolfWave/Views/Shared/PickerSettingRow.swift)

## Purpose
A settings row that pairs the shared row label (13pt medium title over an 11pt secondary subtitle) with a caller-supplied control, normally a menu `Picker`, so picker rows match `ToggleSettingRow` instead of hand-rolling a 12pt title over a 10pt tertiary caption.

## API
```swift
PickerSettingRow(title: String, subtitle: String? = nil) {
    // the control: normally a .menu Picker with .labelsHidden()
}
```

| Param | Type | Notes |
|---|---|---|
| `title` | `String` | 13pt medium, from `SettingRowLabel`. Sentence case. |
| `subtitle` | `String?` | 11pt `.secondary`. May change with the selection (`priorityMode.summary`); wraps vertically and never truncates. `nil` draws the title alone. |
| `content` | `@ViewBuilder () -> Content` | The control. The caller keeps the `Picker`, its accessibility label, and its `.accessibilityIdentifier`; the row only lays it out. |

### Layout
- **Inline** when the row is at least `DSDimension.Settings.inlineActionsMinWidth` (480) wide: label on the leading side, control at the trailing edge, centered on the label, `DSSpace.s4` (12) apart.
- **Stacked** below that: the control moves under the label, `DSSpace.s2` (8) below it, on the label's leading edge, so every row in the card keeps one left edge at the 640pt minimum window.
- `ViewThatFits` picks the layout from the row width alone. The inline label reports an ideal width of 0, so a long or changing subtitle wraps in place instead of flipping the row between layouts when the selection changes.
- The control is drawn at its own ideal width (`fixedSize(horizontal:)`), so a menu picker hugs its longest item. A caller's `.frame(width:)` still wins.

### `SettingRowLabel`
The label column is `SettingRowLabel`, declared in `ToggleSettingRow.swift` (see [toggle-setting-row.md](toggle-setting-row.md)). This row passes `dimsWhenDisabled: true`: a `.disabled(true)` on the row dims the title to `.secondary`, because nothing else would show that the row is unavailable. The subtitle stays `.secondary`: it often explains why the row is off, and information is never below `.secondary`.

## Tokens used
- `DSFont.Size.base` (13) / `.medium`: title (via `SettingRowLabel`)
- `DSFont.Size.sm` (11): subtitle, `.secondary`
- `DSSpace.s0` (2): title-to-subtitle spacing
- `DSSpace.s4` (12): label-to-control gap, inline
- `DSSpace.s2` (8): label-to-control gap, stacked
- `DSDimension.Settings.inlineActionsMinWidth` (480): the inline floor, shared with `ToggleSettingRow`'s status chip

## Anatomy
```mermaid
graph LR
  Row[ViewThatFits horizontal] --> Inline[HStack center, s4, minWidth 480]
  Row --> Stacked[VStack leading, s2]
  Inline --> L1[SettingRowLabel, ideal width 0, fills]
  Inline --> C1[content, ideal width]
  Stacked --> L2[SettingRowLabel]
  Stacked --> C2[content, ideal width, leading]
```

## Accessibility
- The row adds no accessibility element of its own. VoiceOver reads the title, the subtitle, then the caller's `Picker` with the label the caller gives it. Give the picker a label that contains the visible title.
- The caller's `.accessibilityIdentifier` on the `Picker` is untouched, so UI tests keep matching.
- Keyboard: the picker is a native control, so Tab focus, the focus ring, and Space to open the menu are the system's.
- Disabled: `.disabled(true)` on the row disables the picker natively and dims the title one hierarchy step; the subtitle keeps `.secondary`.
- Text sizes come from tokens; the subtitle wraps instead of truncating at any width.

## Do / Don't
- ✅ Use for any row that is a title, an optional description, and one picker (or another compact control, such as a stepper).
- ✅ Put it in the same card as `ToggleSettingRow`s, separated by `Divider()` or `AppConstants.SettingsUI.cardRowSpacing`.
- ✅ Keep `.labelsHidden()` on the picker; the row's title is the visible label.
- ❌ Don't add a second control to one row. Split it.
- ❌ Don't style the subtitle `.tertiary` or below 11pt; information is never below `.secondary`.
- ❌ Don't wrap the picker in its own `HStack { Spacer() }`; the row handles placement in both layouts.

## Example
```swift
PickerSettingRow(title: "Sub / VIP priority", subtitle: priorityMode.summary) {
    Picker("Sub / VIP priority", selection: $priorityMode) {
        ForEach(SongRequestPriorityMode.allCases) { mode in
            Text(mode.displayName).tag(mode)
        }
    }
    .pickerStyle(.menu)
    .labelsHidden()
    .accessibilityIdentifier("songRequests.priorityMode")
}
```
