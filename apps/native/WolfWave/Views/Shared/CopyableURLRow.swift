//
//  CopyableURLRow.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-06-02.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// A settings row that shows a copyable URL: an optional label with a
/// ``StreamerModeBadge``, the URL in a masked monospaced font, an optional
/// helper subtitle, and a trailing ``CopyButton``.
///
/// Folds together the four hand-rolled masked-URL rows in Stream Widgets
/// settings (local / network WebSocket addresses, widget webpage / network
/// widget addresses) so Streamer Mode masking, the badge guard, and the
/// copy-disabled rule live in one place instead of being re-typed per row.
///
/// Streamer Mode behavior is uniform: when `isStreamerMode` is on, the URL is
/// replaced with `StreamerMode.mask(_:style:isOn:)` (style `.url`), the badge renders beside
/// the label, and the copy button (plus any `trailing` accessory) is disabled.
/// Pass `actionsDisabled` for an additional gate (e.g. the server is off).
///
/// A `token=` query value is always shown as dots (see
/// `StreamerMode.maskingToken(in:)`), Streamer Mode or not, so the overlay
/// credential never renders in the clear. Copy still copies the real URL.
///
/// ```swift
/// CopyableURLRow(
///     label: "Local Address",
///     url: connectionURL,
///     isStreamerMode: streamerMode,
///     actionsDisabled: !websocketEnabled,
///     copyAccessibilityLabel: "Copy local connection URL",
///     copyAccessibilityIdentifier: "copyConnectionURLButton"
/// )
/// ```
struct CopyableURLRow<Trailing: View>: View {

    // MARK: - Properties

    /// Optional leading label (e.g. "Local Address"). When `nil` the row leads
    /// straight into the URL, with the badge floated above it when masked.
    var label: String?

    /// The real URL. Used verbatim for copy + any `trailing` action; the
    /// displayed text is run through `StreamerMode.mask` first.
    let url: String

    /// Optional helper line beneath the URL (e.g. "Use this for two-PC setups.").
    /// Rendered as a ``HintRow`` (11pt `.secondary`, wraps).
    var subtitle: String?

    /// SF Symbol leading the subtitle. `nil` uses ``HintRow``'s info circle;
    /// pass `"exclamationmark.triangle.fill"` for a security caveat such as the
    /// network rows' unencrypted-token note.
    var subtitleSymbol: String?

    /// Whether Streamer Mode masking is active. Drives the mask, the badge, and
    /// the disabled state of the copy button + trailing accessory.
    let isStreamerMode: Bool

    /// Extra disable gate beyond Streamer Mode (e.g. the server is stopped).
    var actionsDisabled: Bool = false

    /// Why `actionsDisabled` is on (e.g. "Turn on the Widget Webpage to copy."),
    /// shown as the tooltip and VoiceOver hint. Streamer Mode always wins with
    /// its own fixed reason.
    var actionsDisabledReason: String?

    /// Line limit for the URL text. `nil` lets it wrap freely; pass `2` for the
    /// wide standalone rows that have no competing trailing label column.
    var urlLineLimit: Int?

    /// Text label for the copy button. When `nil` the button renders icon-only.
    var copyLabel: String?

    /// "Copied" feedback label, paired with `copyLabel`.
    var copiedLabel: String?

    /// VoiceOver label for the copy button.
    let copyAccessibilityLabel: String

    /// Accessibility identifier for the copy button.
    var copyAccessibilityIdentifier: String?

    /// Optional trailing accessory rendered after the copy button (e.g.
    /// ``OpenInBrowserButton``). Receives the same effective disabled state via
    /// the caller: pass `isDisabled: actionsDisabled || isStreamerMode`.
    @ViewBuilder var trailing: () -> Trailing

    // MARK: - Init

    /// Creates a row. Only `url`, `isStreamerMode`, and the copy button's
    /// VoiceOver label are required; `trailing` defaults to nothing.
    init(
        label: String? = nil,
        url: String,
        subtitle: String? = nil,
        subtitleSymbol: String? = nil,
        isStreamerMode: Bool,
        actionsDisabled: Bool = false,
        actionsDisabledReason: String? = nil,
        urlLineLimit: Int? = nil,
        copyLabel: String? = nil,
        copiedLabel: String? = nil,
        copyAccessibilityLabel: String,
        copyAccessibilityIdentifier: String? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.label = label
        self.url = url
        self.subtitle = subtitle
        self.subtitleSymbol = subtitleSymbol
        self.isStreamerMode = isStreamerMode
        self.actionsDisabled = actionsDisabled
        self.actionsDisabledReason = actionsDisabledReason
        self.urlLineLimit = urlLineLimit
        self.copyLabel = copyLabel
        self.copiedLabel = copiedLabel
        self.copyAccessibilityLabel = copyAccessibilityLabel
        self.copyAccessibilityIdentifier = copyAccessibilityIdentifier
        self.trailing = trailing
    }

    // MARK: - Derived

    /// Copy + trailing actions are off whenever the server gate is closed or
    /// Streamer Mode is masking the value.
    private var effectiveDisabled: Bool {
        actionsDisabled || isStreamerMode
    }

    /// Tooltip + VoiceOver hint for the disabled buttons, or `nil` while they
    /// are live. A greyed-out button with no explanation reads as broken.
    private var disabledHint: String? {
        if isStreamerMode { return Self.streamerModeHint }
        return actionsDisabled ? actionsDisabledReason : nil
    }

    /// The fixed disabled reason while Streamer Mode is on. Outranks
    /// `actionsDisabledReason`, since turning the server on would not help.
    private static var streamerModeHint: String { "Turn off Streamer Mode to copy." }

    /// The URL as shown: fully masked in Streamer Mode, otherwise with any
    /// `token=` value dotted out so the credential never renders in the clear.
    private var displayURL: String {
        StreamerMode.mask(StreamerMode.maskingToken(in: url), style: .url, isOn: isStreamerMode)
    }

    // MARK: - Body

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DSSpace.s2) {
                details
                Spacer()
                actions
            }
            .frame(minWidth: DSDimension.Settings.inlineActionsMinWidth)

            // Stacked at narrow widths. Pinned to the leading edge so the URL
            // and its buttons share the card's left edge rather than centring.
            VStack(alignment: .leading, spacing: DSSpace.s3) {
                details
                actions
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Label + badge, the (masked) URL, and the optional subtitle hint. The
    /// URL drops to `.secondary` while `actionsDisabled` is on, so an inactive
    /// row reads as inactive without waiting for the tooltip.
    private var details: some View {
        VStack(alignment: .leading, spacing: DSSpace.s0) {
            if let label {
                HStack(spacing: DSSpace.s2) {
                    Text(label)
                        .font(.system(size: DSFont.Size.sm, weight: .medium))
                        .foregroundStyle(.secondary)
                    if isStreamerMode { StreamerModeBadge() }
                }
            } else if isStreamerMode {
                HStack { StreamerModeBadge(); Spacer() }
            }

            Text(verbatim: displayURL)
                .font(.system(size: DSFont.Size.body, design: .monospaced))
                .textSelection(.enabled)
                .contentTransition(.opacity)
                .foregroundStyle(actionsDisabled ? .secondary : .primary)
                .lineLimit(urlLineLimit)
                .fixedSize(horizontal: false, vertical: urlLineLimit != nil)

            if let subtitle {
                HintRow(subtitle, systemImage: subtitleSymbol ?? "info.circle.fill")
                    .padding(.top, DSSpace.s1)
            }
        }
    }

    /// The copy button plus the caller's trailing accessory, sharing one
    /// disabled state and disabled-reason tooltip.
    private var actions: some View {
        HStack(spacing: DSSpace.s2) {
            CopyButton(
                text: url,
                label: copyLabel,
                copiedLabel: copiedLabel,
                isDisabled: effectiveDisabled,
                accessibilityLabel: copyAccessibilityLabel,
                accessibilityIdentifier: copyAccessibilityIdentifier,
                disabledHint: disabledHint
            )
            trailing()
        }
        .fixedSize(horizontal: true, vertical: false)
        .help(disabledHint ?? "")
    }
}

// MARK: - Preview

#Preview("Address rows") {
    VStack(spacing: DSSpace.s6) {
        CopyableURLRow(
            label: "Local Address",
            url: "ws://localhost:8765/?token=abcdef",
            isStreamerMode: false,
            copyAccessibilityLabel: "Copy local connection URL"
        )

        Divider()

        CopyableURLRow(
            label: "Network Address",
            url: "ws://192.168.1.20:8765/?token=abcdef",
            subtitle: "Use this for two-PC setups. The token travels unencrypted on your network.",
            subtitleSymbol: "exclamationmark.triangle.fill",
            isStreamerMode: false,
            copyAccessibilityLabel: "Copy network connection URL"
        )

        Divider()

        CopyableURLRow(
            label: "Local Address",
            url: "ws://localhost:8765/?token=abcdef",
            isStreamerMode: false,
            actionsDisabled: true,
            actionsDisabledReason: "Turn on the WebSocket server to copy.",
            copyAccessibilityLabel: "Copy local connection URL"
        )

        Divider()

        CopyableURLRow(
            url: "http://localhost:8766",
            isStreamerMode: false,
            urlLineLimit: 2,
            copyLabel: "Copy Link",
            copiedLabel: "Copied",
            copyAccessibilityLabel: "Copy widget URL"
        ) {
            OpenInBrowserButton(
                urlString: "http://localhost:8766",
                accessibilityLabel: "Open widget in browser"
            )
        }

        Divider()

        CopyableURLRow(
            label: "Network Address",
            url: "http://192.168.1.20:8766/?token=abcdef",
            subtitle: "Use this for two-PC setups.",
            isStreamerMode: true,
            copyLabel: "Copy Link",
            copiedLabel: "Copied",
            copyAccessibilityLabel: "Copy network widget URL"
        ) {
            OpenInBrowserButton(
                urlString: "http://192.168.1.20:8766",
                isDisabled: true,
                accessibilityLabel: "Open network widget in browser"
            )
        }
    }
    .padding()
    .frame(width: 520)
}
