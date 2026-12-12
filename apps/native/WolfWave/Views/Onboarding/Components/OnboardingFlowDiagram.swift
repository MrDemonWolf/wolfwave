//
//  OnboardingFlowDiagram.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-12-11.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import SwiftUI

/// Welcome's diagram of the whole product: one Apple Music song flowing to the
/// three places WolfWave shows it (Twitch chat, Discord profile, stream overlay).
///
/// Built from the app's own pieces (the album-art placeholder, the partner
/// logos, and real copy such as "Listening to WolfWave" and "!song") rather
/// than an illustration. The connectors draw in once on appear, one after
/// another; under Reduce Motion they appear at once. That is the only motion.
///
/// Wrap it in `OnboardingPreviewFrame`, which labels it as an example and makes
/// it one VoiceOver element. 124pt of content inside a 12pt-padded card: 148pt.
struct OnboardingFlowDiagram: View {

    // MARK: - Types

    /// The three places the song shows up, in the order the rows stack.
    enum Destination: CaseIterable {
        case twitch
        case discord
        case overlay

        /// Row title.
        var name: String {
            switch self {
            case .twitch: "Twitch chat"
            case .discord: "Discord profile"
            case .overlay: "Stream overlay"
            }
        }

        /// The row's second line: what the song looks like there.
        var detail: String {
            switch self {
            case .twitch: "Replies to !song"
            case .discord: "Listening to WolfWave"
            case .overlay: "Now-playing card"
            }
        }

        /// Template-rendered partner logo in the asset catalog.
        var assetName: String {
            switch self {
            case .twitch: "TwitchLogo"
            case .discord: "DiscordLogo"
            case .overlay: "OBSLogo"
            }
        }

        /// Tile fill, the same brand colors as the step's `BrandTile`.
        var tint: AnyShapeStyle {
            switch self {
            case .twitch:
                AnyShapeStyle(AppConstants.Brand.twitch)
            case .discord:
                AnyShapeStyle(AppConstants.Brand.discord)
            case .overlay:
                AnyShapeStyle(LinearGradient(
                    colors: [AppConstants.Brand.obsGradientStart, AppConstants.Brand.obsGradientEnd],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
            }
        }
    }

    // MARK: - Properties

    /// Song title on the source node.
    let title: String
    /// Artist on the source node.
    let artist: String
    /// Seconds to wait before the first connector draws, so a parent's
    /// entrance reveal can finish first.
    var connectorDelay: TimeInterval = 0

    /// `false` until the view appears; flipping it draws the connectors.
    @State private var drawn = false

    // MARK: - Layout Constants

    /// Height of one destination row.
    nonisolated static let rowHeight: CGFloat = 36
    /// Gap between destination rows.
    nonisolated static let rowSpacing: CGFloat = DSSpace.s2
    /// Width of the source node (art plus title and artist).
    private static let sourceWidth: CGFloat = 136
    /// Width of the destination column.
    private static let destinationWidth: CGFloat = 196
    /// Edge of the square destination logo tile.
    private static let tileSize: CGFloat = 22
    /// Edge of the destination logo inside its tile.
    private static let logoSize: CGFloat = 12
    /// Edge of the album art on the source node.
    private static let artSize: CGFloat = 40
    /// The source node's top line, naming where the song plays.
    static var sourceName: String { "Apple Music" }
    /// Edge of the Apple Music badge on the art.
    private static let badgeSize: CGFloat = 16
    /// Diameter of the dots at each connector end.
    private static let dotSize: CGFloat = 4
    /// Extra delay between one connector and the next.
    private static let connectorStagger: TimeInterval = 0.08

    /// Vertical center of each row, from the top of the diagram.
    ///
    /// - Parameters:
    ///   - count: Number of rows.
    ///   - rowHeight: Height of one row.
    ///   - spacing: Gap between rows.
    /// - Returns: One center per row, top to bottom.
    nonisolated static func rowCenters(count: Int, rowHeight: CGFloat, spacing: CGFloat) -> [CGFloat] {
        guard count > 0 else { return [] }
        return (0..<count).map { CGFloat($0) * (rowHeight + spacing) + rowHeight / 2 }
    }

    /// Height of the diagram's content: three rows plus the two gaps (124).
    static var contentHeight: CGFloat {
        let count = CGFloat(Destination.allCases.count)
        return count * rowHeight + max(count - 1, 0) * rowSpacing
    }

    // MARK: - Body

    var body: some View {
        HStack(spacing: 0) {
            source
                .frame(width: Self.sourceWidth, alignment: .leading)
            connectors
            destinations
                .frame(width: Self.destinationWidth)
        }
        .frame(height: Self.contentHeight)
        .padding(DSSpace.s4)
        .subtleCardShell(cornerRadius: DSRadius.lg2)
        .onAppear { drawn = true }
    }

    // MARK: - Source

    /// The song in Apple Music: wolf-mark art with an Apple Music badge, then
    /// "Apple Music" over the title and artist, so the source is named on
    /// screen and not only in the badge's colors.
    private var source: some View {
        HStack(spacing: DSSpace.s2) {
            AlbumArtView(size: Self.artSize)
                .overlay(alignment: .bottomTrailing) {
                    appleMusicBadge
                        .offset(x: DSSpace.s1, y: DSSpace.s1)
                }

            VStack(alignment: .leading, spacing: DSSpace.s0) {
                Text(Self.sourceName)
                    .font(.system(size: DSFont.Size.xs, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(title)
                    .font(.system(size: DSFont.Size.body, weight: .semibold))
                    .lineLimit(1)
                Text(artist)
                    .font(.system(size: DSFont.Size.sm))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    /// A small Apple Music gradient circle with a music note, ringed in the
    /// card color so it separates from the art.
    private var appleMusicBadge: some View {
        Image(systemName: "music.note")
            .font(.system(size: DSFont.Size.xs, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: Self.badgeSize, height: Self.badgeSize)
            .background(
                Circle().fill(LinearGradient(
                    colors: [AppConstants.Brand.appleMusicGradientStart, AppConstants.Brand.appleMusicGradientEnd],
                    startPoint: .top,
                    endPoint: .bottom
                ))
            )
            .overlay(Circle().stroke(Color(nsColor: .controlBackgroundColor), lineWidth: 1.5))
    }

    // MARK: - Connectors

    /// One curve from the source's center to each row's center, drawn in
    /// turn. Fills the width left between the source and the rows.
    private var connectors: some View {
        let centers = Self.rowCenters(
            count: Destination.allCases.count,
            rowHeight: Self.rowHeight,
            spacing: Self.rowSpacing
        )
        let startY = Self.contentHeight / 2
        return ZStack {
            ForEach(Array(centers.enumerated()), id: \.offset) { index, endY in
                let animation = Animation.easeOut(duration: DSMotion.Duration.slow)
                    .delay(connectorDelay + Double(index) * Self.connectorStagger)
                OnboardingFlowConnector(startY: startY, endY: endY, inset: Self.dotSize)
                    .trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(
                        Color.accentColor.opacity(0.5),
                        style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
                    )
                    .motionSafe(animation, value: drawn)

                OnboardingFlowConnectorDot(y: endY, edge: .trailing, size: Self.dotSize)
                    .opacity(drawn ? 1 : 0)
                    .motionSafe(animation, value: drawn)
            }
            OnboardingFlowConnectorDot(y: startY, edge: .leading, size: Self.dotSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Destinations

    /// The three destination rows, stacked to match `rowCenters`.
    private var destinations: some View {
        VStack(spacing: Self.rowSpacing) {
            ForEach(Destination.allCases, id: \.self) { destination in
                row(for: destination)
            }
        }
    }

    /// One destination: a brand tile with the partner logo, then name over detail.
    private func row(for destination: Destination) -> some View {
        HStack(spacing: DSSpace.s2) {
            logoTile(for: destination)
            VStack(alignment: .leading, spacing: 0) {
                Text(destination.name)
                    .font(.system(size: DSFont.Size.sm, weight: .semibold))
                    .lineLimit(1)
                Text(destination.detail)
                    .font(.system(size: DSFont.Size.xs))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DSSpace.s2)
        .frame(height: Self.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: DSRadius.md, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }

    /// A small rounded tile in the partner's color with its white logo. The
    /// near-black OBS tile gets a faint edge so it keeps its shape in Dark.
    private func logoTile(for destination: Destination) -> some View {
        let shape = RoundedRectangle(cornerRadius: DSDimension.Onboarding.iconTileRadius, style: .continuous)
        return Image(destination.assetName)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: Self.logoSize, height: Self.logoSize)
            .foregroundStyle(.white)
            .frame(width: Self.tileSize, height: Self.tileSize)
            .background(shape.fill(destination.tint))
            .overlay {
                if destination == .overlay {
                    shape.stroke(Color.primary.opacity(0.18), lineWidth: 1)
                }
            }
    }
}

// MARK: - Connector Shapes

/// A cubic curve from the left edge at `startY` to the right edge at `endY`,
/// leaving horizontal tangents at both ends so it meets each node square on.
private struct OnboardingFlowConnector: Shape {
    /// Y of the start point, in the shape's own space.
    let startY: CGFloat
    /// Y of the end point.
    let endY: CGFloat
    /// Horizontal gap left at both ends, so the curve meets the end dots.
    let inset: CGFloat

    /// The curve within `rect`. `nonisolated` because `Shape` asks for the
    /// path off the main actor.
    nonisolated func path(in rect: CGRect) -> Path {
        let start = CGPoint(x: rect.minX + inset, y: rect.minY + startY)
        let end = CGPoint(x: rect.maxX - inset, y: rect.minY + endY)
        let midX = (start.x + end.x) / 2
        var path = Path()
        path.move(to: start)
        path.addCurve(
            to: end,
            control1: CGPoint(x: midX, y: start.y),
            control2: CGPoint(x: midX, y: end.y)
        )
        return path
    }
}

/// A small accent dot at one end of the connectors.
private struct OnboardingFlowConnectorDot: View {
    /// Y of the dot's center.
    let y: CGFloat
    /// Which side of the connector area it sits on.
    let edge: HorizontalEdge
    /// Diameter.
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(Color.accentColor)
            .frame(width: size, height: size)
            .frame(
                maxWidth: .infinity,
                maxHeight: .infinity,
                alignment: edge == .leading ? .topLeading : .topTrailing
            )
            .offset(x: edge == .leading ? size / 2 : -size / 2, y: y - size / 2)
    }
}

// MARK: - Preview

#Preview("Light") {
    OnboardingFlowDiagram(title: OnboardingSample.title, artist: OnboardingSample.artist)
        .frame(width: DSDimension.Onboarding.contentMaxWidth)
        .padding(DSSpace.s8)
        .preferredColorScheme(.light)
}

#Preview("Dark") {
    OnboardingFlowDiagram(title: OnboardingSample.title, artist: OnboardingSample.artist)
        .frame(width: DSDimension.Onboarding.contentMaxWidth)
        .padding(DSSpace.s8)
        .preferredColorScheme(.dark)
}
