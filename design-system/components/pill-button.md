# PillButton

**File:** [`apps/native/WolfWave/Views/Onboarding/Components/PillButton.swift`](../../apps/native/WolfWave/Views/Onboarding/Components/PillButton.swift)

## Purpose
Onboarding primary CTA: pill-shaped button with a brand-coloured fill and an inner light highlight. Flat by design, no outer glow halo. Used for "Sign in with Twitch", "Grant Apple Music Access", "Connect Discord", etc.

## API
```swift
PillButton(
    background: AnyShapeStyle(LinearGradient(colors: [DSColor.partnerTwitch, .purple], startPoint: .top, endPoint: .bottom)),
    action: { startTwitchAuth() }
) {
    HStack(spacing: 8) {
        Image("TwitchLogo").renderingMode(.template).resizable().frame(width: 14, height: 14)
        Text("Sign in with Twitch")
    }
}
```

| Param | Type | Notes |
|---|---|---|
| `background` | `AnyShapeStyle` | Brand fill: solid `Color` or `LinearGradient` wrapped in `AnyShapeStyle`. |
| `disabled` | `Bool` | Dims to `opacity 0.65` and locks the button. |
| `action` | `() -> Void` | Tap handler. |
| `label` | `() -> Label` | `@ViewBuilder`, icon + text typically. |

### Fills in use

The label is always white, so every fill must clear AA (4.5:1) against it.

| Step | Fill | White label |
|---|---|---|
| Apple Music ("Allow Apple Music access") | `DSColor.partnerAppleMusicCtaStart` → `partnerAppleMusicCtaEnd` (#E0153A → #C4102F), top to bottom | 4.84:1 to 6.07:1 |
| Twitch ("Connect with Twitch") | `AppConstants.Brand.twitch` (`DSColor.partnerTwitch`, #9146FF) | about 4.6:1 |
| Notifications ("Allow notifications") | `DSColor.brand600` (#0066CC), WolfWave's own blue | about 5.6:1 |

The Apple Music pill does not use the brand gradient, whose white label fails AA (2.92:1). The Apple Music brand tile and glow keep `AppConstants.Brand.appleMusicGradientStart/End`.

### Return key

`PillButton` binds no shortcut itself. A caller that wants Return applies `.keyboardShortcut(.defaultAction)` to the pill. The Apple Music step does: while the wizard footer reads **Skip** it gives up Return, so Return grants access instead of moving past the step.

## Tokens used
- `DSDimension.Onboarding.primaryButtonRadius` (8): rounded rect radius
- `DSDimension.Onboarding.primaryButtonHeight` (32 → rendered 36 for pill weight): fixed height
- `DSFont.Size.md` (14) `.semibold` `.white`: label
- `DSSpace.s7` (20→22): horizontal padding
- Hairline overlay: `white@30%` → `white@0%` top-to-bottom, 0.5pt stroke

## Anatomy
```mermaid
graph TB
  Btn[Button .plain] --> Label[Caller label 14 semibold white]
  Label --> Pad[padding horizontal 22 height 36]
  Pad --> BG[RoundedRectangle radius 8 fill background]
  Pad --> Stroke[RoundedRectangle radius 8 stroke white@30 to 0 gradient 0.5pt]
```

## Accessibility
- Inherits label from the supplied `@ViewBuilder` content; pass meaningful `Text` so VoiceOver gets the verb.
- `.pointerCursor()`: flips to the system pointing cursor on hover.
- Disabled state dims visually *and* sets `.disabled(true)` so VoiceOver announces it.

## Do / Don't
- ✅ Reserve for primary integration CTAs and one-time macOS permission prompts in onboarding (Apple Music, Twitch, Notifications). One per step, centered, with a short secondary caption under it.
- ✅ Keep it flat. The fill plus the hairline highlight carry the affordance, no glow needed.
- ❌ Don't use outside onboarding. Settings panes use `.borderedProminent` for primary actions.
- ❌ Don't omit the brand glyph for integration buttons; the icon makes the destination unmistakable.

## Example
```swift
PillButton(
    background: AnyShapeStyle(DSColor.partnerDiscord),
    action: connectDiscord
) {
    HStack(spacing: 8) {
        Image("DiscordLogo").renderingMode(.template).resizable().frame(width: 14, height: 14)
        Text("Connect Discord")
    }
}
```
