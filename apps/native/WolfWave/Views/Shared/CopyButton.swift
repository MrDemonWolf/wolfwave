//
//  CopyButton.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-03-27.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// A reusable copy-to-clipboard button with optional visual feedback.
/// Shows a checkmark icon briefly after copying.
///
/// Writes through `Pasteboard.copy(_:sensitive:)`, so sensitive values get the
/// shared delayed-clear behavior.
///
/// The icon-only form shows a hover tooltip by default (`helpText`, falling
/// back to `accessibilityLabel`) while it is live. The labelled form already
/// shows its text, and a disabled button shows no tooltip of its own so the
/// caller's disabled-reason `.help` (for example `CopyableURLRow`'s) reads.
struct CopyButton: View {

    // MARK: - Properties

    /// The string written to the pasteboard. Read at click time.
    let text: String
    /// Text shown beside the icon. Text only renders when both `label` and
    /// `copiedLabel` are set; otherwise the button is icon-only.
    var label: String?
    /// Text shown in place of `label` during the feedback window.
    var copiedLabel: String?
    /// Bordered (small control) or borderless (with pointer cursor).
    var buttonStyle: CopyButtonStyle = .bordered
    /// Disables the button, for example under Streamer Mode.
    var isDisabled: Bool = false
    /// Required, because the icon-only form has no visible text.
    var accessibilityLabel: String
    /// Optional UI-test identifier; applied only when non-nil.
    var accessibilityIdentifier: String?
    /// How long the checkmark stays up after a copy, in seconds.
    var feedbackDuration: TimeInterval = 2.0
    /// Clears this value from the general pasteboard after a short delay, but
    /// only if the user has not copied anything else in the meantime.
    /// The delay is `Pasteboard`'s, not `feedbackDuration`.
    var isSensitive = false
    /// Why the button is disabled (e.g. "Turn off Streamer Mode to copy."),
    /// read by VoiceOver as the hint while `isDisabled` is on. Ignored while
    /// the button is live.
    var disabledHint: String?
    /// Hover tooltip for the icon-only form. `nil` falls back to
    /// `accessibilityLabel`. Ignored by the labelled form and while disabled.
    var helpText: String?
    /// Optional side effect fired right after the text is copied (e.g. a parent
    /// status update). The pasteboard write + checkmark feedback are handled
    /// internally regardless.
    var action: (() -> Void)?

    /// True during the feedback window; swaps the icon and label.
    @State private var copied = false
    /// The pending timer that clears `copied`; replaced (and the old one
    /// cancelled) on every click.
    @State private var resetTask: Task<Void, Never>?

    /// VoiceOver hint while the button is live, and the disabled fallback when
    /// no `disabledHint` is given.
    private static let defaultHint = "Copies text to clipboard"

    // MARK: - Body

    var body: some View {
        let button = Button {
            Pasteboard.copy(text, sensitive: isSensitive)
            action?()
            copied = true
            // One reset timer at a time: a new click cancels the previous one,
            // so an earlier click can't end a later click's checkmark early.
            resetTask?.cancel()
            resetTask = Task { @MainActor in
                do {
                    try await Task.sleep(for: .seconds(feedbackDuration))
                } catch {
                    return
                }
                copied = false
            }
        } label: {
            if let label, let copiedLabel {
                HStack(spacing: DSSpace.s1) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: DSFont.Size.sm))
                    Text(copied ? copiedLabel : label)
                        .font(.system(size: DSFont.Size.sm))
                }
            } else {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: DSFont.Size.sm))
            }
        }
        .modifier(CopyButtonStyleModifier(style: buttonStyle))
        .disabled(isDisabled)
        .modifier(CopyButtonTooltipModifier(text: tooltip))
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint(isDisabled ? (disabledHint ?? Self.defaultHint) : Self.defaultHint)
        .accessibilityValue(copied ? "Copied" : "Not copied")

        button.accessibilityIdentifier(optional: accessibilityIdentifier)
    }

    // MARK: - Derived

    /// True when the button renders its text label beside the icon.
    private var showsTextLabel: Bool {
        label != nil && copiedLabel != nil
    }

    /// The default hover tooltip, or `nil` when the button should not add one:
    /// the labelled form already reads, and a disabled button defers to the
    /// caller's disabled-reason `.help`.
    private var tooltip: String? {
        guard !isDisabled, !showsTextLabel else { return nil }
        return helpText ?? accessibilityLabel
    }

    // MARK: - Style

    /// Visual style of the button.
    enum CopyButtonStyle {
        case bordered
        case borderless
    }
}

// MARK: - Style Modifier

/// Applies the button style (and control size or cursor) for a `CopyButtonStyle`.
private struct CopyButtonStyleModifier: ViewModifier {
    let style: CopyButton.CopyButtonStyle

    func body(content: Content) -> some View {
        switch style {
        case .bordered:
            content
                .buttonStyle(.bordered)
                .controlSize(.small)
        case .borderless:
            content
                .buttonStyle(.borderless)
                .pointerCursor()
        }
    }
}

// MARK: - Tooltip Modifier

/// Adds `.help(text)` only when `text` is non-nil, so a button with no
/// tooltip of its own leaves any enclosing `.help` in charge.
private struct CopyButtonTooltipModifier: ViewModifier {
    let text: String?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let text {
            content.help(text)
        } else {
            content
        }
    }
}

// MARK: - Preview

#Preview {
    VStack(spacing: DSSpace.s6) {
        CopyButton(
            text: "ws://localhost:9090",
            accessibilityLabel: "Copy URL"
        )

        CopyButton(
            text: "http://localhost:9091/widget",
            label: "Copy Link",
            copiedLabel: "Copied",
            accessibilityLabel: "Copy widget URL"
        )

        CopyButton(
            text: "brew upgrade wolfwave",
            buttonStyle: .borderless,
            accessibilityLabel: "Copy brew command"
        )
    }
    .padding()
}
