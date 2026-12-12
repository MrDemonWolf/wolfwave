//
//  ViewModifiers.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-02-06.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI
import AppKit

// MARK: - Cursor Modifiers

extension View {
    /// Adds a pointing hand cursor when hovering over this view.
    ///
    /// Use for clickable elements that aren't standard buttons. Wraps SwiftUI's
    /// `.pointerStyle(.link)` (macOS 15+). The system manages push/pop so this
    /// never leaks like a manual `NSCursor.push`/`pop` pair would.
    func pointerCursor() -> some View {
        pointerStyle(.link)
    }
}

// MARK: - Card Style (macOS default surface)

/// Standard macOS card styling on an opaque grouped-content surface.
///
/// Uses the system `controlBackgroundColor` (the macOS default for grouped
/// content) with a `separatorColor` hairline border. Opaque on purpose. The
/// translucent `.glassEffect` version sampled a different backdrop per screen
/// position, so two identical cards rendered as different shades. A solid
/// surface is the same color everywhere and adapts to light and dark on its
/// own. Apply last in the chain: padding goes inside, frame/layout outside.
struct CardModifier: ViewModifier {
    /// When `true`, insets the content by `AppConstants.SettingsUI.cardPadding`
    /// before drawing the surface. `false` is for rows that pad themselves.
    var padded: Bool = true

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: AppConstants.SettingsUI.cardCornerRadius)
        return Group {
            if padded {
                content
                    .padding(AppConstants.SettingsUI.cardPadding)
            } else {
                content
            }
        }
        .background(Color(nsColor: .controlBackgroundColor), in: shape)
        .overlay(shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1))
    }
}

extension View {
    /// Applies the standard macOS card surface with padding and rounded corners.
    func cardStyle() -> some View {
        modifier(CardModifier(padded: true))
    }

    /// Applies the standard macOS card surface without internal padding, for
    /// rows that own their own padding.
    func cardStyleUnpadded() -> some View {
        modifier(CardModifier(padded: false))
    }

}

// MARK: - Subtle Card Shell (0.5pt hairline variant)

/// Quieter sibling of `CardModifier`: the same opaque `controlBackgroundColor`
/// surface, but on a continuous-corner shape with a faint
/// `Color.primary.opacity(0.06)` 0.5pt stroke instead of the 1pt
/// `separatorColor` hairline. This is the card chrome used by onboarding rows,
/// grouped toggle stacks, and the Song Requests setup sheet, which had been
/// hand-rolling identical fill + overlay pairs.
///
/// Adds no padding; callers own their internal padding. Defaults to the
/// settings-card radius; onboarding-language cards pass `DSRadius.lg2`.
struct SubtleCardShellModifier: ViewModifier {
    /// Corner radius of the continuous rounded rectangle, in points.
    var cornerRadius: CGFloat = AppConstants.SettingsUI.cardCornerRadius

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return content
            .background(shape.fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(shape.stroke(Color.primary.opacity(0.06), lineWidth: 0.5))
    }
}

extension View {
    /// Applies the subtle opaque card shell: `controlBackgroundColor` fill with
    /// a 0.5pt `Color.primary.opacity(0.06)` stroke on continuous corners.
    ///
    /// Use for onboarding-language cards and grouped row stacks. Prefer
    /// `cardStyle()` for standard settings cards.
    func subtleCardShell(cornerRadius: CGFloat = AppConstants.SettingsUI.cardCornerRadius) -> some View {
        modifier(SubtleCardShellModifier(cornerRadius: cornerRadius))
    }
}

// MARK: - Pane Title Style (standalone title)

/// Standalone title styling: the biggest heading on a sheet or other view that
/// has no window toolbar above it.
///
/// This is the top step of the type ramp. Settings panes do not use it: the
/// native window toolbar names the selected pane (`SettingsView` sets
/// `navigationTitle`), so a title in the content would repeat it. The custom
/// command editor sheet is the in-app example.
///
/// It sits two clear steps above the section header (`.sectionHeader()`, 17pt)
/// so the eye reads "title → section → label" without ambiguity. Per NN/g
/// visual-hierarchy guidance, the most important element is the biggest, and
/// adjacent levels need a perceptible size step (here 22 → 17 → 11) rather than
/// the old 2pt 17 → 15 collision.
///
/// Carries the `.isHeader` accessibility trait so VoiceOver's heading rotor can
/// jump straight to the title. Use once per standalone view, on its title.
struct PaneTitleModifier: ViewModifier {
    /// Scales the 22pt token relative to the `.title` text style so the title
    /// tracks the user's Dynamic Type setting while keeping its default size.
    @ScaledMetric(relativeTo: .title) private var size = DSFont.Size.x2xl

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: .bold))
            .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// Applies the standalone title style: 22pt bold, tagged as an accessibility header.
    ///
    /// Top of the ramp. One per sheet or window; not for a Settings pane, which
    /// the window toolbar already names. For section titles inside a pane use
    /// `.sectionHeader()`; for a card's own title use `.cardTitle()`; for
    /// in-card labels use `.sectionEyebrow()`.
    func paneTitle() -> some View {
        modifier(PaneTitleModifier())
    }
}

// MARK: - Section Header Style (H2)

/// Section header styling: the title of a section inside a pane.
///
/// H2 of the ramp (17pt semibold), one clear step below `.paneTitle()` (22pt)
/// and above the card step, `.cardTitle()` (13pt). Tagged as an accessibility
/// header so the VoiceOver heading rotor lands on every section. Not for a card
/// inside a section: that is `.cardTitle()`.
struct SectionHeaderModifier: ViewModifier {
    /// Scales the 17pt token relative to the `.title3` text style.
    @ScaledMetric(relativeTo: .title3) private var size = DSFont.Size.lg

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: .semibold))
            .accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// Applies section header styling (17pt semibold, accessibility header).
    func sectionHeader() -> some View {
        modifier(SectionHeaderModifier())
    }
}

// MARK: - Card Title / Card Caption (card-level heading)

/// Card title styling: the heading that opens a settings card.
///
/// The card step of the ramp (13pt semibold), between `.sectionHeader()` (17pt)
/// and the rows inside the card. A `ToggleSettingRow` title is 13pt *medium*, so
/// the semibold weight plus the heading trait are what set the card title above
/// its rows. Tagged as an accessibility header so the VoiceOver heading rotor
/// lands on every card, not only every section.
///
/// Pair it with `.cardCaption()` for the one-line description under it.
struct CardTitleModifier: ViewModifier {
    /// Scales the 13pt token relative to the `.headline` text style.
    @ScaledMetric(relativeTo: .headline) private var size = DSFont.Size.base

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: .semibold))
            .accessibilityAddTraits(.isHeader)
    }
}

/// Card caption styling: the description stacked under a `.cardTitle()`.
///
/// 12pt `.secondary`, one step under the card title and one step over a row
/// subtitle (11pt), so a card reads title → caption → rows. Wraps vertically
/// instead of truncating, since captions are full sentences.
struct CardCaptionModifier: ViewModifier {
    /// Scales the 12pt token relative to the `.callout` text style.
    @ScaledMetric(relativeTo: .callout) private var size = DSFont.Size.body

    func body(content: Content) -> some View {
        content
            .font(.system(size: size))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    /// Applies the card title style: 13pt semibold, tagged as an accessibility header.
    ///
    /// Use once per card, on the text that names it (`Text("Queue settings").cardTitle()`).
    /// For the title of a whole section use `.sectionHeader()`; for a sub-label
    /// inside a card use `.sectionEyebrow()`.
    func cardTitle() -> some View {
        modifier(CardTitleModifier())
    }

    /// Applies the card caption style: 12pt secondary, wrapping vertically.
    ///
    /// The one-line description stacked directly under a `.cardTitle()`.
    func cardCaption() -> some View {
        modifier(CardCaptionModifier())
    }
}

// MARK: - Section Eyebrow (Sentence-case micro-header)

/// Sentence-case micro-header used inside cards to label sub-sections
/// ("Recently played", "Top artists", "Bundle & build"). Replaces the
/// legacy ALL-CAPS + letter-spacing pattern. HIG (macOS 26) prefers
/// sentence case for in-card labels; reserve full caps for tiny eyebrow
/// tags above hero cards only.
struct SectionEyebrowModifier: ViewModifier {
    /// Scales the 11pt token relative to the `.caption` text style.
    @ScaledMetric(relativeTo: .caption) private var size = DSFont.Size.sm

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(.secondary)
    }
}

extension View {
    /// Applies the section eyebrow style: sentence-case, sm, semibold, secondary.
    ///
    /// Use for in-card sub-section labels (e.g. `Text("Recently played").sectionEyebrow()`).
    /// Pairs naturally with a leading SF Symbol via `Label(_, systemImage:)`.
    func sectionEyebrow() -> some View {
        modifier(SectionEyebrowModifier())
    }
}

// MARK: - Body Subtitle / Caption (secondary text levels)

/// Secondary body text that sits under a `.paneTitle()` or `.sectionHeader()`:
/// the one-line "what this does" subtitle, and inline helper copy.
///
/// One source of truth for the `base` (13pt) secondary text that had been
/// hand-rolled as `.font(.system(size: DSFont.Size.base)).foregroundStyle(.secondary)`
/// across most panes. Keeps the ramp at three heading sizes + one body size.
struct FieldSubtitleModifier: ViewModifier {
    /// Scales the 13pt token relative to the `.callout` text style.
    @ScaledMetric(relativeTo: .callout) private var size = DSFont.Size.base

    func body(content: Content) -> some View {
        content
            .font(.system(size: size))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Smallest text level: footnotes, legal lines, timestamps. 10pt secondary.
struct CaptionTextModifier: ViewModifier {
    /// Scales the 10pt token relative to the `.caption2` text style.
    @ScaledMetric(relativeTo: .caption2) private var size = DSFont.Size.xs

    func body(content: Content) -> some View {
        content
            .font(.system(size: size))
            .foregroundStyle(.secondary)
    }
}

extension View {
    /// Secondary subtitle/helper text (13pt secondary). Pairs with a heading.
    func fieldSubtitle() -> some View {
        modifier(FieldSubtitleModifier())
    }

    /// Caption/footnote text (10pt secondary). The bottom of the type ramp.
    func captionText() -> some View {
        modifier(CaptionTextModifier())
    }
}

// MARK: - Stable Width (No State-Change Resize)

extension View {
    /// Sizes the view to the widest of the provided ghost labels so state
    /// changes (idle → running → success, Join → Connecting → Leave) never
    /// resize the button or pill. Ghost labels are laid out but hidden, and
    /// are excluded from hit-testing and accessibility.
    ///
    /// **Apply it to the label inside a `Button`, never to the button.** A
    /// button sizes to its label, so only a wider label makes a wider button.
    /// The ghosts share a `ZStack` with the content because a stack takes the
    /// size of its largest child. An earlier version put them in a
    /// `.background`, which never changes a view's size, so it locked nothing
    /// and every button using it still jumped between states.
    ///
    /// Adapts automatically to localization, dynamic type, and new states;
    /// no magic `minWidth` values needed.
    ///
    /// - Parameters:
    ///   - alignment: Where the content sits inside the reserved width. The
    ///     default `.center` suits a button label. `StatusChip` passes
    ///     `.leading` so a short state keeps its leading edge where a long one
    ///     starts, instead of floating in the middle of the reserved space.
    ///   - ghosts: Every variant the view can show; the widest sets the width.
    func stableWidth<Ghost: View>(
        alignment: Alignment = .center,
        @ViewBuilder ghosts: () -> Ghost
    ) -> some View {
        ZStack(alignment: alignment) {
            ZStack { ghosts() }
                .hidden()
                .accessibilityHidden(true)
                .allowsHitTesting(false)
            self
        }
    }
}

// MARK: - Pinned While Scrolling

extension View {
    /// Keeps the view in sight while its scroll view scrolls: once it would
    /// pass `topInset` from the top of the scroll view, it stays there until
    /// it reaches the end of the `within`-tall column beside it.
    ///
    /// For a short view next to a tall one, such as a live preview beside the
    /// settings that drive it, so a change far down the page is still seen.
    ///
    /// Done with `visualEffect`, which moves the rendered view without
    /// changing layout. Nothing re-lays-out as the pane scrolls, and the
    /// offset cannot feed back into the frame it is computed from.
    ///
    /// - Parameters:
    ///   - topInset: Distance to keep from the scroll view's top edge. Include
    ///     whatever the scroll view sits under (a toolbar).
    ///   - height: Height of the column the view travels within. The view
    ///     never moves past the bottom of it.
    func pinnedWhileScrolling(topInset: CGFloat, within height: CGFloat) -> some View {
        visualEffect { content, proxy in
            let top = proxy.frame(in: .scrollView(axis: .vertical)).minY
            let travel = max(0, height - proxy.size.height)
            return content.offset(y: min(max(0, topInset - top), travel))
        }
    }
}

// MARK: - Skeleton Loading

/// A view modifier that renders the content as a redacted placeholder while
/// `isLoading` is true. Use instead of swapping in custom shimmer rows. The
/// system handles VoiceOver suppression and respects Reduce Motion.
struct SkeletonModifier: ViewModifier {
    /// `true` while the real data is still loading.
    let isLoading: Bool

    func body(content: Content) -> some View {
        content
            .redacted(reason: isLoading ? .placeholder : [])
            .accessibilityHidden(isLoading)
            .allowsHitTesting(!isLoading)
    }
}

extension View {
    /// Renders this view as a redacted placeholder when `isLoading` is true.
    ///
    /// Use for first-paint loading states (queue lists, validation results,
    /// search-in-flight). The redacted reason is `.placeholder`, which renders
    /// the content as opaque shapes. Hit-testing and VoiceOver are suppressed
    /// while loading so the user can't tap or hear stale data.
    func skeleton(_ isLoading: Bool) -> some View {
        modifier(SkeletonModifier(isLoading: isLoading))
    }
}

// MARK: - Motion-Safe Animation

/// Animates changes to `value` with `animation`, or applies them instantly when
/// the user has Reduce Motion on.
///
/// Reads `accessibilityReduceMotion` from the environment so every call site
/// gets the gate without declaring its own `@Environment` property and ternary.
struct MotionSafeAnimationModifier<Value: Equatable>: ViewModifier {
    /// The animation to use when Reduce Motion is off. `nil` means none.
    let animation: Animation?
    /// The value whose changes trigger the animation.
    let value: Value

    /// System Reduce Motion setting; when `true` the animation is dropped.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

extension View {
    /// `.animation(_:value:)` that turns into no animation under Reduce Motion.
    ///
    /// Use in place of a bare `.animation(_:value:)` on any state-change motion
    /// (fades, slides, symbol swaps). Content transitions still apply; they
    /// degrade to step swaps on their own when the animation is `nil`.
    func motionSafe<Value: Equatable>(_ animation: Animation?, value: Value) -> some View {
        modifier(MotionSafeAnimationModifier(animation: animation, value: value))
    }
}

/// `withAnimation` that skips the animation when Reduce Motion is on.
///
/// Pass the calling view's `@Environment(\.accessibilityReduceMotion)` value.
/// A free function cannot read the SwiftUI environment, and taking it as an
/// argument keeps previews and tests that override the environment honest.
///
/// ```swift
/// withMotionSafeAnimation(.easeInOut(duration: DSMotion.Duration.base), reduceMotion: reduceMotion) {
///     proxy.scrollTo(section, anchor: .top)
/// }
/// ```
func withMotionSafeAnimation<Result>(
    _ animation: Animation? = .default,
    reduceMotion: Bool,
    _ body: () throws -> Result
) rethrows -> Result {
    try withAnimation(reduceMotion ? nil : animation, body)
}

// MARK: - Optional Accessibility Identifier

extension View {
    /// Applies `.accessibilityIdentifier` only when `identifier` is non-nil,
    /// leaving the view untouched otherwise.
    ///
    /// SwiftUI's built-in modifier takes a non-optional `String`, so callers
    /// otherwise hand-roll an `if let … else` that returns the bare view. The
    /// `optional:` argument label keeps this from recursing into the built-in.
    /// Omit-when-nil semantics are preserved, so UI-test targeting is unchanged.
    @ViewBuilder
    func accessibilityIdentifier(optional identifier: String?) -> some View {
        if let identifier {
            self.accessibilityIdentifier(identifier)
        } else {
            self
        }
    }
}

// MARK: - Color Hex Initializer

extension Color {
    /// Creates a Color from a hex string (e.g. "#FF0000" or "FF0000").
    ///
    /// Accepts exactly six hex digits after trimming whitespace and one optional
    /// leading `#`. Three-digit shorthand and eight-digit alpha forms return
    /// `nil`. The result is opaque, in the sRGB space.
    ///
    /// `nonisolated`: a pure parser with no main-actor state, so non-UI code
    /// (e.g. the widget theme resolver) can call it off the main actor.
    nonisolated init?(hex: String) {
        var hexString = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if hexString.hasPrefix("#") { hexString.removeFirst() }
        guard hexString.count == 6, let value = UInt64(hexString, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }

    /// Converts the color to an uppercase hex string (e.g. "#FF0000").
    ///
    /// Returns `nil` if the color cannot be represented in the sRGB color space.
    func toHex() -> String? {
        guard let components = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        let r = Int((components.redComponent * 255).rounded())
        let g = Int((components.greenComponent * 255).rounded())
        let b = Int((components.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

// MARK: - Previews

#Preview("Modifier samples") {
    VStack(alignment: .leading, spacing: DSSpace.s5) {
        // The type ramp, top to bottom: 22 → 17 → 13 → 11 headings + body + caption.
        Text("Standalone Title (H1)")
            .paneTitle()

        Text("Section Header (H2)")
            .sectionHeader()

        VStack(alignment: .leading, spacing: DSSpace.s0) {
            Text("Card title")
                .cardTitle()
            Text("Card caption: one sentence on what this card controls.")
                .cardCaption()
        }

        Text("In-card eyebrow")
            .sectionEyebrow()

        VStack(alignment: .leading, spacing: DSSpace.s2) {
            Text("Card with .cardStyle()")
                .cardTitle()
            Text("Opaque surface, internal padding, rounded corners.")
                .cardCaption()
            Text("Caption / footnote level.")
                .captionText()
        }
        .cardStyle()

        Text("Hover for pointer cursor")
            .font(.system(size: DSFont.Size.body))
            .padding(DSSpace.s3)
            .background(Color.accentColor.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: DSRadius.sm))
            .pointerCursor()
    }
    .padding()
    .frame(width: 480)
}
