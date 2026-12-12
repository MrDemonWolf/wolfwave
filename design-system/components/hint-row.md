# HintRow

**File:** [`apps/native/WolfWave/Views/Shared/HintRow.swift`](../../apps/native/WolfWave/Views/Shared/HintRow.swift)

## Purpose
A compact footnote hint: a small secondary SF Symbol followed by secondary text, with no background or tint. Use for an inline tip directly under a control (e.g. "Cooldowns don't apply to you or your mods."). For a note that needs a colored wash, use `CalloutBanner` instead.

It is also the house treatment for two shared notes, so each reads the same everywhere:

- `CopyableURLRow` draws its `subtitle` as a `HintRow` (an info circle by default, `exclamationmark.triangle.fill` for the network rows' security caveat).
- `TwitchConnectionNotice` draws its never-connected prerequisite as a `HintRow` with `lock.fill`, so a lock note never stacks a second washed box under an error banner.

## API
```swift
HintRow("Cooldowns don't apply to you or your mods.")
HintRow("Nothing is uploaded. Everything stays on this Mac.", systemImage: "lock.fill")
```

| Param | Type | Default | Notes |
|---|---|---|---|
| `text` | `String` | (required) | First positional arg. Parsed as Markdown so inline `**bold**` renders. Wraps via `.fixedSize(vertical: true)`. |
| `systemImage` | `String` | `"info.circle.fill"` | Leading SF Symbol, rendered small and secondary. |

## Tokens used
- `DSFont.Size.sm` (11): icon and text
- `DSSpace.s1` (4): icon/text gap

## Anatomy
```mermaid
graph LR
  Row[HStack firstTextBaseline, s1 gap] --> Icon[SF Symbol, sm, secondary]
  Row --> Text[Text, sm, secondary, Markdown, wraps]
```

## Accessibility
- `.accessibilityElement(children: .combine)` reads the icon and text as one element; the icon is `.accessibilityHidden`.
- All-secondary styling is intentional: this is a low-emphasis footnote, not a status signal. Don't use it for state that needs attention (reach for `CalloutBanner`).

## Do / Don't
- ✅ Use for a one-line tip directly under the control it explains.
- ✅ Keep it short: one sentence, or two when the second is a caveat the reader needs (the network-address security note).
- ✅ Use `lock.fill` for a prerequisite ("Connect with Twitch to…") and `exclamationmark.triangle.fill` for a caveat. Keep the text `.secondary` in both.
- ❌ Don't add a background or tint. If it needs emphasis, it is a `CalloutBanner`.
- ❌ Don't stack several HintRows. Fold the guidance into one card sub-section instead.

## Example
```swift
// Directly under the control it explains. For a cooldown note, prefer
// `CommandCooldown(note:)`, which draws this under the sliders.
ToggleSettingRow(title: "Enable Feature", subtitle: "What it does", isOn: $isOn,
                 accessibilityLabel: "Enable Feature", accessibilityIdentifier: "featureToggle")
HintRow("Nothing is uploaded. Everything stays on this Mac.", systemImage: "lock.fill")
```
