# OnboardingPreviewFrame

**File:** [`apps/native/WolfWave/Views/Onboarding/Components/OnboardingPreviewFrame.swift`](../../apps/native/WolfWave/Views/Onboarding/Components/OnboardingPreviewFrame.swift)

## Purpose
Marks an onboarding step's preview as an example. It puts a small "Example" badge on the preview's top edge, turns off clicks, and makes the whole preview one VoiceOver element with a short label. Each step shows the result it produces (the chat reply, the Discord card, the overlay, the banner) using the one made-up song in `OnboardingSample`, and this frame keeps every one of those honest: nothing in it claims to be connected or live.

It adds no layout height (the badge is centered on the top edge) and no extra card. Each preview draws its own surface, so wrapping it never makes a card inside a card.

## API
```swift
OnboardingPreviewFrame(
    accessibilityLabel: String,       // starts with "Example:"
    accessibilityIdentifier: String,  // "onboarding.preview.<step>"
    content: () -> Content            // @ViewBuilder
)
```

| Param | Type | Notes |
|---|---|---|
| `accessibilityLabel` | `String` | The one sentence VoiceOver reads. Take it from `OnboardingSample.Label` so it starts with "Example:" and has no emoji. |
| `accessibilityIdentifier` | `String` | UI-test handle: `onboarding.preview.welcome`, `.appleMusic`, `.discord`, `.twitch`, `.overlay`, `.alerts`. |
| `content` | `@ViewBuilder () -> Content` | The preview. It draws its own surface. |

| Static | Value | Notes |
|---|---|---|
| `badgeText` | `"Example"` | The badge copy. |

## Tokens used
- `DSFont.Size.xs` (10) `.semibold`: badge text, `.secondary`
- `DSSpace.s2` (8) / `DSSpace.s0` (2): badge horizontal / vertical padding
- `DSSpace.s4` (12): badge inset from the trailing edge
- Badge capsule: `Color(nsColor: .windowBackgroundColor)` fill with a 1pt `Color.primary.opacity(0.14)` edge, the same hairline as `.onboardingTintedToggleShell`'s off state

## Anatomy
```mermaid
graph TD
  F["content() · maxWidth infinity · allowsHitTesting false"] --> B["overlay topTrailing: Example capsule · padding.trailing s4 · top guide = its center"]
  F --> A["accessibilityElement children ignore · label · isImage · identifier"]
```

The badge sits top-trailing because that is the one corner every preview leaves clear: the Discord header, the chat names, and the banner icon all sit top-leading.

## Accessibility
- One element per preview (`children: .ignore`) with the `.isImage` trait, so VoiceOver never walks into the chat lines, the Discord card's parts, or the overlay's web view.
- The label starts with "Example:", so the badge is hidden from VoiceOver instead of being read twice.
- Keep emoji out of the label: VoiceOver reads them by name ("wolf face"). The Twitch label says "Playing:" where the reply shows "🐺 ▶️ Playing:".
- `.allowsHitTesting(false)`: a preview is a picture of a result, not a control, so a reused Settings view (hover help, pointer cursor) never reacts.
- Reduce Motion: the frame adds no motion. Previews that move go through `.motionSafe`.

## Do / Don't
- ✅ Wrap every onboarding preview in it, with a label from `OnboardingSample.Label`.
- ✅ Use only `OnboardingSample` data inside: never the user's real track, account, or channel.
- ✅ Hide the preview while a step is busy (Apple Music denied, Twitch signing in or showing an error), so the fix-it UI gets the room.
- ❌ Don't add a card or background around the content. The preview draws its own.
- ❌ Don't put a control inside. It cannot be clicked, and VoiceOver cannot reach it.
- ❌ Don't use it outside onboarding. Settings previews (the Discord pane, Stream Widgets) show the user's own data, which is not an example.

## Example
```swift
OnboardingPreviewFrame(
    accessibilityLabel: OnboardingSample.Label.twitch,
    accessibilityIdentifier: "onboarding.preview.twitch"
) {
    OnboardingChatPreview()
}
```
