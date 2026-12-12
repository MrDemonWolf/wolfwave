//
//  BrandTile.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-05-07.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

// MARK: - BrandTileGlyph

/// Glyph sizing standards for `BrandTile`. Lives in a non-generic enum because
/// `BrandTile` is generic, and a static on a generic type can't be referenced
/// without specifying its type parameters. One source of truth so every step's
/// glyph renders at the same size instead of each call site picking its own.
enum BrandTileGlyph {
    /// Font for an SF Symbol glyph inside the tile (size + weight).
    static var font: Font {
        .system(size: DSFont.Size.x3xl, weight: .semibold)
    }

    /// Square edge for a brand-logo image glyph (template-rendered asset).
    /// Keeps Discord / Twitch / OBS marks at one size.
    static var assetSize: CGFloat { 30 }

    // MARK: - Shared Glyph Builders

    /// A single-tint gradient `BrandTile` with a white SF Symbol glyph — the
    /// shape shared by the Preferences, Permissions, and Notifications steps.
    ///
    /// - Parameters:
    ///   - systemName: SF Symbol name for the glyph.
    ///   - tint: Fill color, fading slightly toward the bottom-trailing corner.
    static func symbol(_ systemName: String, tint: Color) -> some View {
        BrandTile(
            background: AnyShapeStyle(
                LinearGradient(
                    colors: [tint, tint.opacity(0.75)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            ),
            glyph: Image(systemName: systemName)
                .font(BrandTileGlyph.font)
                .foregroundStyle(.white)
        )
    }

    /// A template-rendered brand-logo image glyph at the standard `assetSize`,
    /// to be passed as the `glyph:` of a per-brand `BrandTile` (Discord, Twitch,
    /// OBS steps). Not for the smaller in-button logos, which keep their own size.
    static func asset(_ name: String) -> some View {
        Image(name)
            .renderingMode(.template)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: assetSize, height: assetSize)
            .foregroundStyle(.white)
    }
}

// MARK: - BrandTile

/// Rounded-square brand tile used as the visual anchor for each onboarding
/// integration step, sized by `AppConstants.OnboardingUI.brandTileSize`.
///
/// Renders a flat brand-colored fill (`Color` or `LinearGradient`) and centers
/// an arbitrary glyph (typically `Image` at white tint). No shadow and no
/// inner-highlight bevel; flat per the brand rules.
/// Decorative: hidden from VoiceOver, so the step title carries the meaning.
/// Most call sites go through `BrandTileGlyph.symbol(_:tint:)` or pass
/// `BrandTileGlyph.asset(_:)` as the glyph rather than building one by hand.
struct BrandTile<Background: ShapeStyle, Glyph: View>: View {

    // MARK: - Properties

    /// Fill style: a flat brand `Color` or a gradient.
    let background: Background
    /// Centered content, normally a white symbol or template logo.
    let glyph: Glyph

    // MARK: - Body

    var body: some View {
        // Flat: a colored fill with no shadow and no glassy white
        // inner-highlight bevel (the flat-surface brand rule). The owner
        // asked for no drop shadow under these icons (2026-12-11).
        RoundedRectangle(cornerRadius: AppConstants.OnboardingUI.brandTileRadius, style: .continuous)
            .fill(background)
            .frame(
                width: AppConstants.OnboardingUI.brandTileSize,
                height: AppConstants.OnboardingUI.brandTileSize
            )
            .overlay(glyph)
            .accessibilityHidden(true)
    }
}

// MARK: - Previews

#Preview("Brand tiles") {
    HStack(spacing: 24) {
        BrandTile(
            background: AnyShapeStyle(AppConstants.Brand.twitch),
            glyph: Image(systemName: "bolt.fill")
                .font(BrandTileGlyph.font)
                .foregroundStyle(.white)
        )

        BrandTile(
            background: AnyShapeStyle(AppConstants.Brand.discord),
            glyph: Image(systemName: "bubble.left.and.bubble.right.fill")
                .font(BrandTileGlyph.font)
                .foregroundStyle(.white)
        )

        BrandTile(
            background: AnyShapeStyle(
                LinearGradient(
                    colors: [
                        AppConstants.Brand.appleMusicGradientStart,
                        AppConstants.Brand.appleMusicGradientEnd
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            ),
            glyph: Image(systemName: "music.note")
                .font(BrandTileGlyph.font)
                .foregroundStyle(.white)
        )
    }
    .padding()
}
