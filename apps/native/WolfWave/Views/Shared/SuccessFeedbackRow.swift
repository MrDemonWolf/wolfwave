//
//  SuccessFeedbackRow.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-03-27.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// A reusable success checkmark + text row.
/// Used in onboarding and settings views to confirm an action was successful.
///
/// The checkmark takes `DSColor.success` through `DSColor.glyph(for:in:)`, so
/// in Light appearance it draws in the darker `glyphSuccessLight` token and
/// keeps 3:1 against a light surface.
struct SuccessFeedbackRow: View {

    // MARK: - Properties

    /// The success message. Changing it re-runs the checkmark bounce and
    /// cross-fades the text.
    let text: String
    /// Weight of the message text.
    var fontWeight: Font.Weight = .regular

    /// Picks the Light-appearance success glyph colour.
    @Environment(\.colorScheme) private var colorScheme

    // MARK: - Body

    var body: some View {
        HStack(spacing: DSSpace.s2) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: DSFont.Size.md))
                .foregroundStyle(DSColor.glyph(for: DSColor.success, in: colorScheme))
                .symbolEffect(.bounce, value: text)
            Text(text)
                .font(.system(size: DSFont.Size.base, weight: fontWeight))
                .foregroundStyle(.secondary)
                .contentTransition(.opacity)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Success: \(text)")
    }
}

// MARK: - Preview

#Preview {
    VStack(spacing: DSSpace.s4) {
        SuccessFeedbackRow(text: "Discord Status enabled!")
        SuccessFeedbackRow(text: "You're all set!", fontWeight: .medium)
    }
    .padding()
}
