# CopyButton

**File:** [`apps/native/WolfWave/Views/Shared/CopyButton.swift`](../../apps/native/WolfWave/Views/Shared/CopyButton.swift)

## Purpose
Copy-to-clipboard button with a checkmark confirmation. Two variants: bordered (form rows) and borderless (compact inline use, e.g. URL row).

## API
```swift
CopyButton(text: "ws://localhost:9090", accessibilityLabel: "Copy URL")
```

| Param | Type | Notes |
|---|---|---|
| `text` | `String` | Pasteboard payload. |
| `label` | `String?` | Optional visible label. When provided, `copiedLabel` is required. |
| `copiedLabel` | `String?` | Replaces `label` for `feedbackDuration` seconds after the press. |
| `buttonStyle` | `CopyButtonStyle` | `.bordered` (default) or `.borderless`. |
| `isDisabled` | `Bool` | Locks the button. |
| `accessibilityLabel` | `String` | Required. |
| `accessibilityIdentifier` | `String?` | Optional UI-test hook. |
| `feedbackDuration` | `TimeInterval` | Default 2.0s. How long the checkmark stays after the latest press; a new press restarts the window. |
| `isSensitive` | `Bool` | Default false. When true, `Pasteboard.copy(_:sensitive:)` clears the general pasteboard after 30s, but only if the user has not copied anything else since (change count and string both unchanged). Use for tokens and secrets. |
| `disabledHint` | `String?` | Default nil. While `isDisabled` is on, VoiceOver reads this as the hint instead of "Copies text to clipboard", so a greyed-out button says why (e.g. "Turn off Streamer Mode to copy."). `CopyableURLRow` passes its disabled reason here. |
| `helpText` | `String?` | Default nil. Hover tooltip for the icon-only form; `nil` shows `accessibilityLabel`. Ignored by the labelled form and while disabled. |
| `action` | `(() -> Void)?` | Optional side effect fired right after the copy (e.g. a parent status update). Pasteboard write + checkmark still happen regardless. |

## Tokens used
- `DSFont.Size.sm` (11): icon + label
- `.bordered` style + `.controlSize(.small)`: matches inline form controls
- `.borderless` style + `.pointerCursor()`: for inline trailing-edge use in URL rows
- Icons: `doc.on.doc` (idle) → `checkmark` (copied): semantic state swap

## Anatomy
```mermaid
graph LR
  Button --> Either{label provided?}
  Either -->|yes| Labelled[HStack, Image + Text, sm]
  Either -->|no| IconOnly[Image, sm]
  Labelled -.copied.-> SwapText[copiedLabel + checkmark]
  IconOnly -.copied.-> SwapIcon[checkmark glyph]
  IconOnly -.live.-> Tip[".help(helpText ?? accessibilityLabel)"]
```

## Accessibility
- `accessibilityLabel` describes the *target* of the copy ("Copy widget URL"), not the action.
- `accessibilityHint = "Copies text to clipboard"` while live; while disabled it reads `disabledHint` when given.
- The icon-only form shows a hover tooltip by default (`helpText ?? accessibilityLabel`), so a pointer user can tell what the bare glyph copies. It adds none while disabled, so an enclosing disabled-reason `.help` (such as `CopyableURLRow`'s "Turn off Streamer Mode to copy.") is the one that shows. The labelled form adds none: its text already reads.
- `accessibilityValue` flips to `"Copied"` for `feedbackDuration` seconds; VoiceOver users get confirmation.
- `accessibilityIdentifier` is only applied when non-nil, so no empty-string identifier is emitted when omitted.
- Routes through the shared `Pasteboard.copy(_:)` helper (wraps `NSPasteboard.general`, the standard macOS clipboard).

## Do / Don't
- ✅ Use bordered variant in forms/rows where it sits next to a `TextField` or a value display.
- ✅ Use borderless inline with a URL or command text.
- ✅ Pair with a short `label`/`copiedLabel` ("Copy Link" / "Copied") for important affordances.
- ✅ Use `action:` to fire a parent side effect on copy (e.g. a "Code copied" status) instead of hand-rolling a bespoke copy button.
- ❌ Don't roll your own NSPasteboard call. Use this for the visual confirmation, or `Pasteboard.copy(_:)` when you only need the write.
- ❌ Don't reduce `feedbackDuration` below 1.5s; the checkmark needs to register.
- ❌ Don't chain your own `.help(...)` on an icon-only button. Pass `helpText:` so it carries one tooltip.

## Example
```swift
CopyButton(
    text: widgetURL,
    label: "Copy Link",
    copiedLabel: "Copied",
    accessibilityLabel: "Copy widget URL",
    accessibilityIdentifier: "widget.copyURL"
)
```
