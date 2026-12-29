//
//  StreamDeckSetupStatus.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-12-28.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation

/// Decides what the Stream Deck setup steps say and which buttons work.
///
/// Pure and `nonisolated` so the rules are testable without the view.
nonisolated enum StreamDeckSetupStatus {

    // MARK: - Nested Types

    /// What step 1 offers.
    enum Install: Equatable {
        /// Elgato's app isn't on this Mac, so there is nothing to install into.
        case needsStreamDeckApp
        /// This build has no plugin inside; the setup guide covers building it.
        case needsManualBuild
        /// The bundled plugin can be opened in the Stream Deck app.
        case available
    }

    /// What step 2 offers.
    enum Connect: Equatable {
        /// The Stream Deck app isn't on this Mac.
        case needsStreamDeckApp
        /// The shared server isn't listening, so the plugin has nothing to reach.
        case serverNotReady
        /// Ready to send the token.
        case available
        /// Sent; waiting for the plugin to connect.
        case waiting
        /// Sent, and nothing connected in time.
        case noAnswer
        /// A Stream Deck plugin is connected now.
        case connected
    }

    /// Where the last press of Connect got to.
    enum Attempt: Equatable {
        case none, waiting, noAnswer
    }

    // MARK: - Public Methods

    /// Resolves step 1. A missing Stream Deck app comes first: a plugin file is
    /// useless without it.
    static func install(hasStreamDeckApp: Bool, hasBundledPlugin: Bool) -> Install {
        guard hasStreamDeckApp else { return .needsStreamDeckApp }
        return hasBundledPlugin ? .available : .needsManualBuild
    }

    /// Resolves step 2. A live connection outranks everything, including a
    /// timed-out attempt that connected late.
    static func connect(
        hasStreamDeckApp: Bool,
        isServerListening: Bool,
        controlConnections: Int,
        attempt: Attempt
    ) -> Connect {
        if isServerListening, controlConnections > 0 { return .connected }
        guard hasStreamDeckApp else { return .needsStreamDeckApp }
        guard isServerListening else { return .serverNotReady }
        switch attempt {
        case .none: return .available
        case .waiting: return .waiting
        case .noAnswer: return .noAnswer
        }
    }
}
