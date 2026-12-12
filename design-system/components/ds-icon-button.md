# DSIconButton

**File:** [`apps/native/WolfWave/Views/Shared/DSIconButton.swift`](../../apps/native/WolfWave/Views/Shared/DSIconButton.swift)

## Purpose
Single-glyph bordered button sized to height-match `CopyButton` and other `.bordered .small` controls. Use it whenever you'd otherwise hand-roll `Button { Image(systemName:) } .buttonStyle(.bordered) .controlSize(.small)`. Hand-rolled icon buttons collapse to a narrower frame than their text-label neighbors, which is why eye/copy pairs visually drift.

## API
```swift
DSIconButton(
    systemImage: "eye",
    action: { isRevealed.toggle() },
    accessibilityLabel: "Reveal token",
    accessibilityIdentifier: "websocketTokenRevealButton"
)
```

| Param | Type | Notes |
|---|---|---|
| `systemImage` | `String` | SF Symbol name. |
| `action` | `() -> Void` | Tap handler. |
| `isDisabled` | `Bool` | Defaults `false`. |
| `accessibilityLabel` | `String` | Required. Describes the action ("Reveal token", not "Eye"). |
| `accessibilityIdentifier` | `String?` | For UI tests. |
| `helpText` | `String?` | Hover tooltip. `nil` (default) shows `accessibilityLabel`. Pass it when the tooltip should read differently from the VoiceOver label. |

## Tokens used
- `DSFont.Size.sm` (11): glyph size matches `CopyButton` icon.
- `DSDimension.IconButton.minWidth` (22) / `minHeight` (20): pins frame so bordered chrome aligns with text-labeled siblings.
- `.buttonStyle(.bordered)` + `.controlSize(.small)`: standard macOS small bordered control.

## Anatomy
```mermaid
graph LR
  Btn[Button, bordered, .small] --> Frame["frame minW=22 minH=20"]
  Frame --> Icon[Image systemName, sm]
```

## Accessibility
- `accessibilityLabel` is **required** at the API boundary; pass an action-describing string ("Reveal token", "Regenerate"), not the glyph name.
- `accessibilityIdentifier` is only applied when non-nil, so the button never emits an empty-string identifier when omitted.
- Disabled state surfaced via `.disabled(isDisabled)`.
- Every icon-only button gets a hover tooltip by default: `.help(helpText ?? accessibilityLabel)`. Pointer users see the same action name VoiceOver reads, without each call site remembering a `.help`. For different wording pass `helpText:` rather than chaining a second `.help(...)`, so the button carries one tooltip.

## Do / Don't
- ✅ Use beside `CopyButton` or any other `.bordered .small` text control; they'll height-match.
- ✅ Pass a real `accessibilityLabel` (action verb, not icon name). It doubles as the tooltip.
- ❌ Don't chain your own `.help(...)` on the button. Use `helpText:`.
- ❌ Don't wrap in another `Button` or apply a second `buttonStyle`.
- ❌ Don't override `.font(...)` to change glyph size. Adjust `DSFont.Size.sm` at the token level if a redesign is warranted.

## Example
```swift
HStack(spacing: DSSpace.s1h) {
    SecureField("Token", text: $tokenDraft)
        .textFieldStyle(.roundedBorder)

    DSIconButton(
        systemImage: isTokenRevealed ? "eye.slash" : "eye",
        action: { isTokenRevealed.toggle() },
        accessibilityLabel: isTokenRevealed ? "Hide token" : "Reveal token",
        accessibilityIdentifier: "websocketTokenRevealButton"
    ) // tooltip defaults to the accessibility label

    CopyButton(
        text: currentToken,
        label: "Copy",
        copiedLabel: "Copied",
        accessibilityLabel: "Copy auth token"
    )
}
```

The token editor disables its input and Save button while Keychain work runs off
the UI thread, preventing repeated submissions during a save.
