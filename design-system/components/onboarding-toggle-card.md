# OnboardingToggleCard

**File:** [`apps/native/WolfWave/Views/Onboarding/Components/OnboardingToggleCard.swift`](../../apps/native/WolfWave/Views/Onboarding/Components/OnboardingToggleCard.swift)

## Purpose
An onboarding-styled toggle row: a tinted SF Symbol tile, a title + subtitle, and a trailing switch inside a bordered card. Shared by the Preferences and Notifications onboarding steps, which previously kept byte-identical private copies of the layout.

## API
```swift
OnboardingToggleCard(
    icon: "bell.badge",
    iconColor: .orange,
    title: "Song change alerts",
    subtitle: "A banner when the track changes.",
    isOn: $songChangeEnabled,
    accessibilityLabel: "Song change alerts",
    accessibilityIdentifier: "onboarding.toggle.songChange"
)
```

| Param | Type | Notes |
|---|---|---|
| `icon` | `String` | SF Symbol shown in the tinted leading tile. |
| `iconColor` | `Color` | Tile tint (15% fill + glyph). |
| `title` | `String` | Semibold lead line. |
| `subtitle` | `String` | One-line muted explanation; wraps if needed. |
| `isOn` | `Binding<Bool>` | Backing toggle state. |
| `accessibilityLabel` | `String` | Spoken name for the switch. |
| `accessibilityIdentifier` | `String` | UI-test handle for the switch. |
| `showsCardBackground` | `Bool` (default `true`) | `true` draws the card's own `subtleCardShell`. Set `false` for chrome-free rows stacked inside one shared grouped container (the Notifications step's alert group). |
| `density` | `OnboardingToggleCard.Density` (default `.regular`) | `.regular` pads `contentPadding` (14) on every side: 60pt rows. `.compact` keeps 14 left and right but pads `DSSpace.s1h` (6) top and bottom: 44pt rows, so the Notifications step's three alerts fit under its banner example. |

| Static | Value | Notes |
|---|---|---|
| `OnboardingToggleCard.contentPadding` | `DSSpace.s5` (14) | The one inner padding for every onboarding toggle card. This row and `.onboardingTintedToggleShell` both use it, and content laid under a shell (the Discord step's Listen-buttons row and status line) aligns to it. |

### Disabled state
Put the row inside a `.disabled(true)` container (the Notifications step does until the user allows alerts). The row reads `@Environment(\.isEnabled)` and dims only the icon tile (to 0.5); the switch draws the system disabled look. The title and subtitle are never dimmed, so a user who has not allowed notifications can still read what each alert does. Don't add an `.opacity` over the whole group: secondary text at 50% falls near 2:1 and the off switches vanish in Dark.

## Tokens used
- `DSSpace.s5` (14): outer padding, via `OnboardingToggleCard.contentPadding` (shared with the tinted shell); `.compact` keeps it left and right only
- `DSSpace.s1h` (6): top and bottom padding in `.compact` density
- `DSSpace.s4` (12): tile ↔ text ↔ switch spacing
- `DSSpace.s0` (2): title ↔ subtitle gap
- `DSFont.Size.base` (13): title; icon glyph
- `DSFont.Size.sm` (11): subtitle
- `DSRadius.lg2` (12): card corner (via `subtleCardShell`)
- `AppConstants.OnboardingUI.iconTileSize` (28): icon tile side
- `AppConstants.OnboardingUI.iconTileRadius` (7): icon tile corner (mirrors the brand tile's 25% ratio)
- `DSMotion.Duration.base`: the enabled/disabled fade of the icon tile, via `.motionSafe`

The card chrome comes from the shared `.subtleCardShell(cornerRadius: DSRadius.lg2)` modifier (see [`view-modifiers.md`](view-modifiers.md)): opaque `controlBackgroundColor` fill with a `Color.primary.opacity(0.06)` 0.5pt stroke.

## Anatomy
```mermaid
graph LR
  Card[HStack spacing s4, padding contentPadding s5, or s5 by s1h when compact] --> Tile[ZStack iconTileSize, tinted tile iconTileRadius + glyph, 0.5 opacity when disabled]
  Card --> Text[VStack spacing s0, title base / subtitle sm secondary]
  Card --> Spacer
  Card --> Switch[Toggle .switch labelsHidden]
```

## Accessibility
- The switch carries the caller's `accessibilityLabel` + `accessibilityIdentifier`.
- The icon tile is decorative and hidden from VoiceOver; the title/subtitle convey meaning.
- Disabled rows keep full-contrast title and subtitle text (only the tile and the switch dim).

## Do / Don't
- ✅ Use for the boolean opt-ins on the Preferences and Notifications onboarding steps.
- ✅ Use `.compact` only for rows grouped under one container below an example preview, where the step would otherwise not fit.
- ❌ Don't use in settings panes; those use `ToggleSettingRow` (the settings-language equivalent).

## Example
```swift
OnboardingToggleCard(
    icon: "power",
    iconColor: .blue,
    title: "Launch at login",
    subtitle: "Start WolfWave when you sign in.",
    isOn: $launchAtLogin,
    accessibilityLabel: "Launch at login",
    accessibilityIdentifier: "onboarding.toggle.launch"
)
```

---

## `.onboardingTintedToggleShell(...)` (same file)

Card chrome for the onboarding "smart toggle" cards (Discord presence, OBS Stream Widgets): a neutral opaque card with a 1pt `Color.primary.opacity(0.14)` edge when off (the 0.06 hairline vanished in dark appearance), that brightens with a brand-tinted fill, stroke, and glow when on. Wraps a `ToggleSettingRow`; includes `OnboardingToggleCard.contentPadding` (`DSSpace.s5`, 14) padding and the on/off ease animation (`DSMotion.Duration.base`), applied through `.motionSafe` so it snaps instead of fading under Reduce Motion. The Discord and OBS steps used to carry byte-identical copies of this chrome.

```swift
ToggleSettingRow(...)
    .onboardingTintedToggleShell(
        isOn: presenceEnabled,
        tint: AppConstants.Brand.discord,
        fillOpacity: 0.10,
        glowOpacity: 0.18,
        glowRadius: 18,
        glowYOffset: 6
    )
```

| Param | Notes |
|---|---|
| `isOn` | Drives the tinted fill, stroke, and glow. |
| `tint` | Brand color (Discord blurple, `.accentColor` for OBS widgets). |
| `fillOpacity` | Enabled fill opacity (Discord 0.10, OBS 0.08). |
| `glowOpacity` / `glowRadius` / `glowYOffset` | Enabled glow shadow (Discord 0.18 / 18 / 6, OBS 0.16 / 16 / 4). |

- Off state renders exactly like `.subtleCardShell(cornerRadius: DSRadius.lg2)`.
- Enabled stroke is always `tint.opacity(0.40)` at 0.5pt.
- ✅ Use for onboarding toggles that light up a brand integration.
- ❌ Don't use in settings panes; settings cards stay neutral (`cardStyle()`).
