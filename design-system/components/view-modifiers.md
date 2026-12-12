# ViewModifiers

**File:** [`apps/native/WolfWave/Views/Shared/ViewModifiers.swift`](../../apps/native/WolfWave/Views/Shared/ViewModifiers.swift)

## Purpose

Bundle of cross-cutting SwiftUI view modifiers, each exposed as a chainable extension on
`View`: the card surfaces, the heading ramp, the pointer cursor, the loading skeleton, the
width-stabilizer, the Reduce Motion animation gate, and the optional accessibility identifier. Plus two `Color` helpers for
hex round-tripping. Every settings pane reaches for at least one of these, so the file is
the single place the neutral card chrome and the type ramp are defined.

## API

```swift
extension View {
    func cardStyle() -> some View
    func cardStyleUnpadded() -> some View
    func subtleCardShell(cornerRadius: CGFloat = AppConstants.SettingsUI.cardCornerRadius) -> some View
    func pointerCursor() -> some View
    func skeleton(_ isLoading: Bool) -> some View
    func paneTitle() -> some View        // standalone title (sheet), not a Settings pane
    func sectionHeader() -> some View    // H2
    func cardTitle() -> some View        // card title (H3)
    func cardCaption() -> some View      // card description under cardTitle()
    func sectionEyebrow() -> some View   // H3
    func fieldSubtitle() -> some View    // body
    func captionText() -> some View      // caption
    func stableWidth<Ghost: View>(
        alignment: Alignment = .center,
        @ViewBuilder ghosts: () -> Ghost
    ) -> some View
    func motionSafe<Value: Equatable>(_ animation: Animation?, value: Value) -> some View
    @ViewBuilder func accessibilityIdentifier(optional identifier: String?) -> some View
}

extension Color {
    nonisolated init?(hex: String)
    func toHex() -> String?
}

func withMotionSafeAnimation<Result>(
    _ animation: Animation? = .default,
    reduceMotion: Bool,
    _ body: () throws -> Result
) rethrows -> Result
```

### `.cardStyle()` / `.cardStyleUnpadded()`

Wraps content in the standard macOS card surface.

```swift
content
  .padding(DSDimension.Settings.cardPadding)   // unless cardStyleUnpadded
  .background(
    Color(nsColor: .controlBackgroundColor),
    in: RoundedRectangle(cornerRadius: DSDimension.Settings.cardCornerRadius)
  )
  .overlay(
    RoundedRectangle(cornerRadius: DSDimension.Settings.cardCornerRadius)
      .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
  )
```

- **Why opaque, not glass:** the previous `.glassEffect` version was translucent, so each card sampled a different backdrop by screen position. Wallpaper bloom made two identical cards render as different shades. `controlBackgroundColor` is the macOS default grouped-content surface. It is opaque (the same color everywhere) and adapts to light and dark on its own. A `separatorColor` hairline gives the native card edge.
- **When to use:** any grouped settings region. Default container.
- **When _not_:** inside another card (no nesting), or for full-bleed hero sections.
- **Real-color cards keep their color** (they do not route through this modifier): the Discord brand card, callout / status banners (semantic info / warn / error tints), icon and accent chips, and share-card exports (opaque `windowBackgroundColor` for image render). Tinted sub-cards (Advanced danger red, Song Request orange / quaternary, App Visibility indigo notice, WebSocket blue info) still hand-roll because the modifier has no `tint:` option. A future `CardModifier(padded:tint:)` could fold those in.

### `.subtleCardShell(cornerRadius:)`

Quieter sibling of `cardStyle()`: the same opaque `controlBackgroundColor` surface, but on a continuous-corner shape with a faint `Color.primary.opacity(0.06)` 0.5pt stroke instead of the 1pt `separatorColor` hairline. Adds no padding; callers own their internal padding.

```swift
content
  .background(
    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
      .fill(Color(nsColor: .controlBackgroundColor))
  )
  .overlay(
    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
      .stroke(Color.primary.opacity(0.06), lineWidth: 0.5)
  )
```

- **When to use:** onboarding rows (`OnboardingToggleCard`), grouped toggle stacks (the Notifications step's alert group), and the Song Requests setup sheet's step/recap groups. These sites used to hand-roll identical fill + overlay pairs.
- **When _not_:** standard settings cards; use `cardStyle()`. The onboarding smart-toggle cards (Discord, OBS) use `.onboardingTintedToggleShell(...)` (see [`onboarding-toggle-card.md`](onboarding-toggle-card.md)), whose off state matches this shell exactly.

### `.pointerCursor()`

Pointing-hand cursor on hover for clickable non-Button views (`Image`, `Text` with `.onTapGesture`, etc.).

- Wraps SwiftUI `.pointerStyle(.link)` (macOS 15+); never leaks like a manual `NSCursor.push/pop` pair would.
- (`.disabledCursor(_:)` was removed; it was unused. If you need a not-allowed cursor, gate the parent `Button` with `.disabled(true)` and let the system pick.)
- (`.interactiveRow(isEnabled:)` was also removed in the 2.1.0 dead-code sweep. For a row that acts as a button, use a real `Button` with `.buttonStyle(.plain)` and pair it with `pointerCursor()`.)

### `.skeleton(_:)`

Renders content as a redacted placeholder while loading. Suppresses hit-testing and VoiceOver so users can't tap or hear stale data.

```swift
QueueRow(item: placeholder).skeleton(isLoading)
```

- Wraps `.redacted(reason: isLoading ? .placeholder : [])` with `.accessibilityHidden(isLoading)` + `.allowsHitTesting(!isLoading)`.
- **When to use:** first-paint loading states with content shape (lists, grids, stat cards).
- **When _not_:** for short, indeterminate spinners; `ProgressView()` is the right tool there.

### Heading ramp: `.paneTitle()` / `.sectionHeader()` / `.cardTitle()` / `.sectionEyebrow()`

Standardized heading typography. Each adds `.isHeader` for VoiceOver where appropriate and
scales via `@ScaledMetric` for Dynamic Type.

- `.paneTitle()` (top of the ramp): `DSFont.Size.x2xl` (22) / `.bold`. For a standalone title with no window toolbar above it, such as a sheet (the custom command editor). **Not for a Settings pane:** the native window toolbar names the selected pane (`navigationTitle`), so a title in the content would repeat it. Use it at most once per sheet or window.
- `.sectionHeader()` (H2): `DSFont.Size.lg` (17) / `.semibold`. The title of a section inside a Settings pane. Its description stacks under it, never trailing on the right.
- `.cardTitle()` (card step): `DSFont.Size.base` (13) / `.semibold`, scaled relative to `.headline`, with the `.isHeader` trait. The title that opens a settings card. A `ToggleSettingRow` title is 13 *medium*; the semibold weight and the heading trait are what set the card title above its rows. Use it instead of a hand-rolled `.font(.system(size: DSFont.Size.base, weight: .semibold))`, and never put a 17pt `.sectionHeader()` on a card inside a section.
- `.cardCaption()`: `DSFont.Size.body` (12), `.secondary`, scaled relative to `.callout`, wrapping vertically. The one-sentence description stacked directly under `.cardTitle()`. One step below the card title, one step above a row subtitle (11).
- `.sectionEyebrow()`: sentence-case micro-header for a sub-section inside a card (11). See [`section-eyebrow.md`](section-eyebrow.md).
- Body text: `.fieldSubtitle()` (13) and `.captionText()` (10).

Every Settings pane reads in four steps: the window toolbar names the pane, `.sectionHeader()` names the section, `.cardTitle()` + `.cardCaption()` open each card, and each row is a `ToggleSettingRow` / `PickerSettingRow` (13 medium title over 11 secondary subtitle).

```swift
VStack(alignment: .leading, spacing: DSSpace.s0) {
    Text("Queue settings").cardTitle()
    Text("How requests line up and how many each viewer can add.").cardCaption()
}
```

A lint rule for ad-hoc card titles is deferred until every pane has migrated to `.cardTitle()`.

The old `.sectionSubHeader()` (15) was retired 2026-06-05 because it collided with the
former 17pt pane title. Do not reintroduce a size between 14 and 17.

### `.stableWidth(ghosts:)`

Sizes a view to the widest of a set of invisible ghost variants, so a label that swaps text
("Connect" to "Disconnect") does not resize its container mid-animation. `AsyncActionButton`
uses it to pin its width across the idle / running / success phases.

`alignment` (default `.center`) places the content inside the reserved width. A button label
keeps the centered default. `StatusChip` passes `.leading`, so its visible pill hugs the
current label at the leading edge of the reserved footprint instead of floating a short
label ("Off") away from its glyph.

### `.motionSafe(_:value:)` / `withMotionSafeAnimation(_:reduceMotion:_:)`

The Reduce Motion gate for state-change animation, so call sites stop repeating
`reduceMotion ? nil : animation` ternaries.

- `.motionSafe(_:value:)` is `.animation(_:value:)` routed through `MotionSafeAnimationModifier`, which reads `accessibilityReduceMotion` from the environment and passes `nil` when it is on. Use it in place of a bare `.animation(_:value:)`.
- `withMotionSafeAnimation(_:reduceMotion:_:)` wraps `withAnimation` and passes `nil` when `reduceMotion` is true. A free function cannot read the environment, so the caller passes its own `@Environment(\.accessibilityReduceMotion)` value. `SettingsNavRail` uses it for the jump-nav scroll.

```swift
chip.motionSafe(DSMotion.Spring.snappy, value: state)

withMotionSafeAnimation(.easeInOut(duration: DSMotion.Duration.base), reduceMotion: reduceMotion) {
    proxy.scrollTo(section, anchor: .top)
}
```

### `.accessibilityIdentifier(optional:)`

Applies an identifier only when the string is non-nil, so callers can pass an optional
without an `if let` at every call site.

### `Color(hex:)` / `Color.toHex()`

Parse a `#RRGGBB` / `#RRGGBBAA` string into a `Color`, and back. Used by the widget
appearance settings (`WebSocketSettingsView`), which persist user-picked overlay colors as
hex strings. `init?(hex:)` is `nonisolated` so it can be called off the main actor.

## Tokens used

- `DSDimension.Settings.cardPadding` (16) and `DSDimension.Settings.cardCornerRadius` (14) for `cardStyle()` and the `subtleCardShell` default. Call sites reach them through the `AppConstants.SettingsUI` alias, which re-exports the generated `DSDimension.Settings` values; `tokens.json` is still the source of truth.
- `DSRadius.lg2` (12) is what onboarding-language cards pass to `subtleCardShell(cornerRadius:)`.
- `DSFont.Size.x2xl` / `.lg` / `.base` / `.body` / `.sm` / `.xs` for the seven text modifiers, each behind `@ScaledMetric`.
- `DSRadius.sm` (6) for the clip shape in the file's `#Preview`.
- `Color(nsColor: .controlBackgroundColor)` and `Color(nsColor: .separatorColor)` for the card surface and hairline. System colors on purpose: they are the macOS grouped-content surface and adapt to appearance.

## Anatomy

```mermaid
graph LR
    Content["any View"]
    Content -. .cardStyle() .-> Card["padding 16 → controlBackgroundColor fill → separator hairline, radius 14"]
    Content -. .subtleCardShell() .-> Shell["controlBackgroundColor fill → primary 6% stroke 0.5pt, continuous corners"]
    Content -. .paneTitle() / .sectionHeader() / .cardTitle() .-> Heading["scaled size + weight + .isHeader"]
    Content -. .cardCaption() / .sectionEyebrow() .-> Secondary["scaled size + .secondary"]
    Content -. .skeleton(true) .-> Redacted["redacted + hit-testing off + VoiceOver hidden"]
    Content -. .stableWidth(ghosts:) .-> Stable["ZStack of hidden ghosts, widest wins"]
```

## Accessibility

- `paneTitle()`, `sectionHeader()`, and `cardTitle()` add `.accessibilityAddTraits(.isHeader)`, so VoiceOver users can jump between sections and cards with the heading rotor. `cardCaption()` and `sectionEyebrow()` do not; add the trait on the container when an eyebrow labels a section.
- All seven text modifiers size through `@ScaledMetric`, so they follow the user's text size setting. `cardCaption()` and `fieldSubtitle()` wrap vertically instead of truncating.
- `skeleton(true)` hides the content from VoiceOver and disables hit testing, so a placeholder is never read aloud or tapped.
- `motionSafe(_:value:)` and `withMotionSafeAnimation` drop the animation under Reduce Motion; the state change still lands instantly.
- `pointerCursor()` is a hover affordance only; it does not change focus or keyboard behavior.
- `accessibilityIdentifier(optional:)` exists so UI tests can target rows without every call site branching on an optional.

## Do / Don't

- ✅ Reach for `cardStyle()` before drawing your own rounded rectangle.
- ✅ Combine `pointerCursor()` with any custom `.onTapGesture` to make affordance obvious.
- ✅ Use the heading ramp (pane title 22, section 17, card 13 semibold, eyebrow 11). A heading that needs a size not on the ramp is a sign the hierarchy is wrong, not that the ramp is missing a step.
- ✅ Open each settings card with `.cardTitle()` and, when it needs a description, `.cardCaption()` stacked under it.
- ❌ Don't hand-roll a card title with `.font(.system(size: DSFont.Size.base, weight: .semibold))`; it misses the heading trait.
- ❌ Don't hand-roll your own card surface. `cardStyle()` is the neutral settings-card chrome; `subtleCardShell()` is the quieter onboarding/setup variant.
- ❌ Don't hand-roll hover states on rows. Use a `Button` with `.buttonStyle(.plain)`.
- ❌ Don't nest `cardStyle()` inside `cardStyle()`.

## Example

```swift
VStack(alignment: .leading, spacing: DSSpace.s2) {
    Text("Bundle & build")
        .cardTitle()
    Text("What this build is and where it came from.")
        .cardCaption()
    Text("Recently played")
        .sectionEyebrow()
    Text("Opaque surface, internal padding, rounded corners.")
        .fieldSubtitle()
    Text("Caption / footnote level.")
        .captionText()
}
.cardStyle()
```

The Debug tab's Components gallery renders this ramp, both card shells, the skeleton, and
the pointer cursor live (`Views/Debug/DesignSystem/ComponentGallery+Status.swift`).
