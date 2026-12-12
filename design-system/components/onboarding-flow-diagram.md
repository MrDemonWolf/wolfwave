# OnboardingFlowDiagram

**File:** [`apps/native/WolfWave/Views/Onboarding/Components/OnboardingFlowDiagram.swift`](../../apps/native/WolfWave/Views/Onboarding/Components/OnboardingFlowDiagram.swift)

## Purpose
Welcome's picture of the whole product: one Apple Music song flowing to the three places WolfWave shows it (Twitch chat, Discord profile, stream overlay). It is built from the app's own pieces (the `AlbumArtView` wolf-mark placeholder, the partner logos, and real copy such as "Listening to WolfWave" and "!song"), not an illustration.

## API
```swift
OnboardingFlowDiagram(
    title: String,
    artist: String,
    connectorDelay: TimeInterval = 0
)
```

| Param | Type | Notes |
|---|---|---|
| `title` | `String` | Song title on the source node. Pass `OnboardingSample.title`. |
| `artist` | `String` | Artist on the source node. Pass `OnboardingSample.artist`. |
| `connectorDelay` | `TimeInterval` (default `0`) | Wait before the first connector draws, so a parent's entrance reveal can finish first. |

| Static | Value | Notes |
|---|---|---|
| `Destination` | `.twitch`, `.discord`, `.overlay` | Row order. Each case has `name`, `detail`, `assetName`, and `tint`. |
| `rowHeight` | 36 | One destination row. |
| `rowSpacing` | `DSSpace.s2` (8) | Gap between rows. |
| `rowCenters(count:rowHeight:spacing:)` | `[18, 62, 106]` for 3 / 36 / 8 | Where each connector ends. Pure, unit-tested. |
| `contentHeight` | 124 | Three rows plus two gaps. The source node is centered on it, so its center (62) is the middle row's center. |
| `sourceName` | "Apple Music" | The source node's top line, so the source is named on screen, not only by the badge. |

| Destination | Name | Detail | Logo | Tile fill |
|---|---|---|---|---|
| `.twitch` | Twitch chat | Replies to !song | `TwitchLogo` | `AppConstants.Brand.twitch` |
| `.discord` | Discord profile | Listening to WolfWave | `DiscordLogo` | `AppConstants.Brand.discord` |
| `.overlay` | Stream overlay | Now-playing card | `OBSLogo` | OBS gradient (`obsGradientStart` to `obsGradientEnd`) plus a `Color.primary.opacity(0.18)` edge |

## Tokens used
- `DSSpace.s4` (12): card padding (124 content + 24 = 148 tall at the 440 content width)
- `DSSpace.s2` (8): art-to-text gap, row spacing, row padding, tile-to-text gap
- `DSSpace.s1` (4): Apple Music badge offset; `DSSpace.s0` (2): title-to-artist gap
- `DSRadius.lg2` (12): card corner, via `.subtleCardShell`
- `DSRadius.md` (8): row corner, `Color.primary.opacity(0.05)` fill, no border
- `DSDimension.Onboarding.iconTileRadius` (7): 22pt logo tile corner
- `DSFont.Size.body` (12) semibold title; `DSFont.Size.sm` (11) artist and row name; `DSFont.Size.xs` (10) row detail and the semibold secondary "Apple Music" line
- `DSMotion.Duration.slow` (0.32): each connector's draw, `.easeOut`, 0.08 s stagger
- Apple Music badge: 16pt circle in `appleMusicGradientStart` to `appleMusicGradientEnd` with a white `music.note`
- Connectors: `Color.accentColor.opacity(0.5)`, 1.5pt round caps; 4pt `Color.accentColor` dots at each end

## Anatomy
```mermaid
graph LR
  C["HStack · height contentHeight 124 · padding s4 · subtleCardShell lg2"] --> S["source 136 wide: AlbumArtView 40 + Apple Music badge, Apple Music / title / artist"]
  C --> L["connectors (fills the rest): 3 cubic curves from the source center to each row center, trim drawn by .motionSafe"]
  C --> D["destinations 196 wide: VStack spacing s2 of 3 rows, 36 tall"]
  D --> R["row: 22pt logo tile + name / detail, primary 5% fill, radius md"]
```

## Accessibility
- Wrap it in `OnboardingPreviewFrame` with `OnboardingSample.Label.welcome`. The frame makes the whole diagram one element, so VoiceOver reads one sentence instead of six loose labels.
- `AlbumArtView` already hides itself from VoiceOver.
- Reduce Motion: the connectors draw through `.motionSafe`, so they appear at once with no draw. They are the only motion on the screen.
- Light and Dark: the card, rows, and text use adaptive colors. The near-black OBS tile carries a faint edge so it keeps its shape on a dark card.

## Do / Don't
- ✅ Use it once, on Welcome, as the "what WolfWave does" picture.
- ✅ Pass the `OnboardingSample` song, never the user's real track.
- ❌ Don't add a fourth destination without updating `Destination`, the label in `OnboardingSample.Label.welcome`, and the tests that pin `rowCenters` and `contentHeight`.
- ❌ Don't animate anything else in it. One drawn moment is the whole motion budget.
- ❌ Don't tint the usernames or row names with brand colors; the color lives in the tiles only.

## Example
```swift
OnboardingPreviewFrame(
    accessibilityLabel: OnboardingSample.Label.welcome,
    accessibilityIdentifier: "onboarding.preview.welcome"
) {
    OnboardingFlowDiagram(title: OnboardingSample.title, artist: OnboardingSample.artist)
}
```
