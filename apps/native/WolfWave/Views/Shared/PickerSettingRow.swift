//
//  PickerSettingRow.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-12-11.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// A settings row with a title, an optional subtitle, and a control the caller
/// supplies, normally a menu `Picker`.
///
/// The picker counterpart of ``ToggleSettingRow``: the label column is the same
/// ``SettingRowLabel`` (13pt medium title over an 11pt secondary subtitle), so
/// a switch row and a picker row in one card share type sizes and a left edge.
///
/// When the row is at least `DSDimension.Settings.inlineActionsMinWidth` wide,
/// the control sits at the trailing edge, centered on the label. Narrower, it
/// moves under the label, in the text column, so it never squeezes the title
/// into a tall column. The fit is judged on the row width alone, not on the
/// subtitle's length, so a subtitle that changes with the selection wraps in
/// place instead of flipping the layout.
///
/// The caller keeps the `Picker`, its accessibility label, and its
/// `.accessibilityIdentifier`; this view only lays them out.
struct PickerSettingRow<Content: View>: View {

    // MARK: - Properties

    /// Row title.
    let title: String
    /// Description under the title. May change with the selection; wraps
    /// vertically and never truncates. `nil` draws the title alone.
    let subtitle: String?
    /// The control, normally a `.menu` `Picker` with `.labelsHidden()`.
    let content: Content

    // MARK: - Init

    /// Creates a picker row.
    ///
    /// - Parameters:
    ///   - title: Row title (13pt medium).
    ///   - subtitle: Optional description under the title (11pt secondary).
    ///   - content: The control to lay out beside or under the label.
    init(title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    // MARK: - Body

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: DSSpace.s4) {
                label
                    // Ideal width 0 so the fit check measures the row width,
                    // not the subtitle drawn on one line; the label still takes
                    // every point the control leaves it.
                    .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
                control
            }
            .frame(minWidth: DSDimension.Settings.inlineActionsMinWidth)

            VStack(alignment: .leading, spacing: DSSpace.s2) {
                label
                control
            }
        }
    }

    // MARK: - Private Views

    /// The shared title-over-subtitle column, dimmed when the row is disabled.
    private var label: some View {
        SettingRowLabel(title: title, subtitle: subtitle, dimsWhenDisabled: true)
    }

    /// The caller's control at its own ideal width, so a menu picker hugs its
    /// longest item instead of stretching across the row.
    private var control: some View {
        content
            .fixedSize(horizontal: true, vertical: false)
    }
}

// MARK: - Preview

#Preview {
    @Previewable @State var priority = "boost"
    @Previewable @State var maxSize = 25

    VStack(alignment: .leading, spacing: DSSpace.s6) {
        VStack(alignment: .leading, spacing: AppConstants.SettingsUI.cardRowSpacing) {
            PickerSettingRow(
                title: "Sub / VIP priority",
                subtitle: priority == "boost"
                    ? "Subscribers and VIPs move ahead of everyone else."
                    : "Everyone waits in the same line."
            ) {
                Picker("Sub and VIP request priority", selection: $priority) {
                    Text("Boost").tag("boost")
                    Text("No priority").tag("none")
                }
                .pickerStyle(.menu)
                .labelsHidden()
            }

            Divider()

            PickerSettingRow(title: "Max queue size") {
                Picker("Max queue size", selection: $maxSize) {
                    ForEach([10, 25, 50], id: \.self) { size in
                        Text("\(size)").tag(size)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
            }
        }
        .cardStyle()

        PickerSettingRow(title: "Disabled picker", subtitle: "Dims with its row.") {
            Picker("Disabled picker", selection: $maxSize) {
                Text("25").tag(25)
            }
            .pickerStyle(.menu)
            .labelsHidden()
        }
        .disabled(true)
        .cardStyle()
    }
    .padding()
    .frame(width: 560)
}

#Preview("Narrow (stacked)") {
    @Previewable @State var priority = "boost"

    PickerSettingRow(
        title: "Sub / VIP priority",
        subtitle: "Subscribers and VIPs move ahead of everyone else."
    ) {
        Picker("Sub and VIP request priority", selection: $priority) {
            Text("Boost").tag("boost")
            Text("No priority").tag("none")
        }
        .pickerStyle(.menu)
        .labelsHidden()
    }
    .cardStyle()
    .padding()
    .frame(width: 360)
}
