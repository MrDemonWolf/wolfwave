# BrandTile

**File:** [`apps/native/WolfWave/Views/Onboarding/Components/BrandTile.swift`](../../apps/native/WolfWave/Views/Onboarding/Components/BrandTile.swift)

## Purpose
56×56 rounded-square brand mark used as the visual anchor at the top of each onboarding integration step (Twitch, Discord, Apple Music). Solid or gradient fill and a centered glyph. Flat: no drop shadow and no inner highlight.

## API
```swift
BrandTile(
    background: LinearGradient(
        colors: [DSColor.partnerAppleMusicStart, DSColor.partnerAppleMusicEnd],
        startPoint: .top,
        endPoint: .bottom
    ),
    glyph: Image(systemName: "music.note")
        .font(.system(size: 28, weight: .semibold))
        .foregroundStyle(.white)
)
```

| Param | Type | Notes |
|---|---|---|
| `background` | `Background: ShapeStyle` | Generic over `ShapeStyle`; pass a `Color` or `LinearGradient` directly. |
| `glyph` | `Glyph: View` | Centered content. Usually `Image` (SF Symbol or asset) tinted white. |

## Tokens used
- `DSDimension.Onboarding.brandTileSize` (56): width × height
- `DSDimension.Onboarding.brandTileRadius` (14): corner radius
- Hairline overlay: `white@30%` → `white@0%` top-to-bottom, 0.5pt stroke
- Shadow: none (flat tile, no drop shadow)
- Glyph convention: SF Symbol ~28pt, white foreground

## Anatomy
```mermaid
graph TB
  Tile[RoundedRectangle 56×56 radius 14 fill background] --> Stroke[Stroke white@30→0 gradient 0.5pt]
  Tile --> Glyph[Overlay: caller glyph centered]
```

## Accessibility
- Decorative. `.accessibilityHidden(true)` by default. Pair with a labelled step heading.
- Don't read the brand name twice (tile + step title). The title is the labelled element.

## Do / Don't
- ✅ One tile per onboarding step, top-centered above the step heading.
- ✅ Pair brand colour and glyph from the same partner palette (`DSColor.partnerTwitch`, etc.).
- ❌ Don't reuse outside onboarding. The size is tuned for that wizard's vertical rhythm.
- ❌ Don't supply a tinted glyph in a non-white colour. White glyphs keep their contrast on the brand fill.

## Example
```swift
BrandTile(
    background: DSColor.partnerTwitch,
    glyph: BrandTileGlyph.asset("TwitchLogo")
)
```
