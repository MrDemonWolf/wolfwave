//
//  CustomCommand.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-07-15.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation

// MARK: - CommandPermission

/// Who is allowed to run a custom command.
///
/// Levels are treated as a minimum bar: a broadcaster passes every gate, a
/// moderator passes everything below `broadcaster`, and so on. `subscriber` and
/// `vip` both grant to the badge holder plus anyone more privileged.
nonisolated enum CommandPermission: String, Codable, CaseIterable, Sendable, Identifiable {
    case everyone
    case subscriber
    case vip
    case moderator
    case broadcaster

    /// Identifiable conformance for the settings picker. The raw value is
    /// also the persisted form, so renaming a case breaks stored commands.
    var id: String { rawValue }

    /// Short label for the settings picker.
    var label: String {
        switch self {
        case .everyone: return "Everyone"
        case .subscriber: return "Subscribers"
        case .vip: return "VIPs"
        case .moderator: return "Moderators"
        case .broadcaster: return "Broadcaster only"
        }
    }

    /// Whether `context` clears this permission bar. `.moderator` admits the
    /// broadcaster too (via `isPrivileged`).
    func allows(_ context: BotCommandContext) -> Bool {
        switch self {
        case .everyone:
            return true
        case .subscriber:
            return context.isSubscriber || context.isVIP || context.isPrivileged
        case .vip:
            return context.isVIP || context.isPrivileged
        case .moderator:
            return context.isPrivileged
        case .broadcaster:
            return context.isBroadcaster
        }
    }
}

// MARK: - ReplyDelivery

/// How WolfWave sends a custom command's response to Twitch chat.
nonisolated enum ReplyDelivery: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Threaded reply to the chatter's message. The default, and what every
    /// command created before this setting existed keeps doing.
    case reply
    /// Plain chat message, not attached to the chatter's message.
    case message
    /// Twitch announcement (the highlighted `/announce` box). Needs the bot to
    /// be a moderator and the `moderator:manage:announcements` scope. When
    /// Twitch refuses, WolfWave falls back to a reply.
    case announce

    /// Identifiable conformance for the settings picker; also the persisted form.
    var id: String { rawValue }

    /// Short label for the settings picker.
    var label: String {
        switch self {
        case .reply: return "Reply to chatter"
        case .message: return "Plain chat message"
        case .announce: return "Announcement"
        }
    }

    /// One-line description shown under the picker.
    var help: String {
        switch self {
        case .reply: return "Threaded under the message that ran the command."
        case .message: return "A normal bot message, not tied to anyone."
        case .announce:
            return "Highlighted announcement box. Bot must be a mod. Falls back to a reply if Twitch says no."
        }
    }
}

// MARK: - AnnounceStatus

/// Result of the last announcement send, persisted under
/// `AppConstants.UserDefaults.customCommandAnnounceStatus` so the Custom
/// Commands card can explain why an announcement came through as a reply.
nonisolated enum AnnounceStatus: String, Sendable {
    /// Announcements work (or none has been tried yet).
    case ok
    /// Token lacks `moderator:manage:announcements`. Reconnect to grant it.
    case scopeMissing
    /// The signed-in account is not a moderator of the channel.
    case notModerator
    /// Twitch rejected the announcement for another reason.
    case failed

    /// Maps a Helix `/chat/announcements` HTTP status to a status.
    ///
    /// 401 is read as a missing scope (the token predates the announcements
    /// scope), 403 as "not a moderator"; anything else non-2xx is `.failed`.
    static func from(statusCode: Int) -> AnnounceStatus {
        switch statusCode {
        case 200..<300: return .ok
        case 401: return .scopeMissing
        case 403: return .notModerator
        default: return .failed
        }
    }

    /// Banner text for the streamer, or `nil` when everything is fine.
    var bannerMessage: String? {
        switch self {
        case .ok:
            return nil
        case .scopeMissing:
            return "Announcements need a new Twitch permission. Reconnect Twitch to grant it. "
                + "Until then those commands send a normal reply."
        case .notModerator:
            return "Announcements need the signed-in account to be a moderator. Type /mod <account> in your chat. "
                + "Until then those commands send a normal reply."
        case .failed:
            return "Twitch refused the last announcement, so WolfWave sent a normal reply instead. "
                + "Check the log if it keeps happening."
        }
    }
}

// MARK: - CustomCommand

/// A user-defined chat command: a trigger that replies with a fixed template,
/// optionally interpolating variables (`$user`, `$song`, `$1`, …).
///
/// Persisted as JSON in `UserDefaults` by ``CustomCommandStore`` and turned into
/// a runtime ``CustomBotCommand`` for the dispatcher.
nonisolated struct CustomCommand: Codable, Identifiable, Sendable, Equatable {

    /// Bounds shared by persisted-command validation and the settings controls.
    /// Seconds. A stored value outside the range, or off the `cooldownStep`
    /// grid, fails import/load validation.
    static let globalCooldownRange: ClosedRange<Double> = 0...30
    /// Per-user cooldown bounds, in seconds. See ``globalCooldownRange``.
    static let userCooldownRange: ClosedRange<Double> = 0...60
    /// Slider step, in seconds. Valid cooldowns are multiples of it from the
    /// range's lower bound.
    static let cooldownStep: Double = 5

    /// Stable identity across edits (also the SwiftUI list id).
    var id: UUID

    /// Primary trigger, normalized to a leading `!` and lowercased (e.g. `!hug`).
    var trigger: String

    /// Reply template. Supports the variables listed in ``CustomCommandRenderer``.
    var response: String

    /// Comma-separated extra triggers, same syntax as the built-in command alias
    /// fields (`hug2, embrace`). Normalized storage keeps them without the
    /// leading `!`, joined with `", "`.
    var aliases: String

    /// Who may run the command.
    var permission: CommandPermission

    /// Whether the command responds at all.
    var enabled: Bool

    /// Channel-wide cooldown in seconds (mods/broadcaster bypass).
    var globalCooldown: Double

    /// Per-user cooldown in seconds (mods/broadcaster bypass).
    var userCooldown: Double

    /// How the response is sent. Absent in pre-2.1.1 storage, decoded as `.reply`.
    var delivery: ReplyDelivery

    /// Memberwise init. Defaults describe a blank draft for the editor: no
    /// trigger, everyone allowed, enabled, 15 s cooldowns, threaded reply.
    init(
        id: UUID = UUID(),
        trigger: String = "",
        response: String = "",
        aliases: String = "",
        permission: CommandPermission = .everyone,
        enabled: Bool = true,
        globalCooldown: Double = 15,
        userCooldown: Double = 15,
        delivery: ReplyDelivery = .reply
    ) {
        self.id = id
        self.trigger = trigger
        self.response = response
        self.aliases = aliases
        self.permission = permission
        self.enabled = enabled
        self.globalCooldown = globalCooldown
        self.userCooldown = userCooldown
        self.delivery = delivery
    }

    // Hand-written so commands stored before `delivery` existed still decode.
    // A synthesized decoder would throw on the missing key and the store would
    // then wipe every command to `[]`.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        trigger = try container.decode(String.self, forKey: .trigger)
        response = try container.decode(String.self, forKey: .response)
        aliases = try container.decodeIfPresent(String.self, forKey: .aliases) ?? ""
        permission = try container.decode(CommandPermission.self, forKey: .permission)
        enabled = try container.decode(Bool.self, forKey: .enabled)
        globalCooldown = try container.decode(Double.self, forKey: .globalCooldown)
        userCooldown = try container.decode(Double.self, forKey: .userCooldown)
        delivery = try container.decodeIfPresent(ReplyDelivery.self, forKey: .delivery) ?? .reply
    }

    /// Trigger normalized for matching: trimmed, lowercased, single leading `!`.
    /// Empty when the raw trigger has no usable characters.
    var normalizedTrigger: String {
        CustomCommand.normalizeTrigger(trigger)
    }

    /// Normalizes a raw trigger string to the stored/matched form.
    ///
    /// Trims outer spaces, lowercases, strips every leading `!`, then adds
    /// exactly one back. Inner whitespace is kept (see ``containsWhitespace(_:)``).
    /// Returns `""` when nothing is left.
    static func normalizeTrigger(_ raw: String) -> String {
        let stripped = raw.trimmingCharacters(in: .whitespaces)
            .lowercased()
            .drop { $0 == "!" }
        return stripped.isEmpty ? "" : "!\(stripped)"
    }

    /// Whether a normalized trigger or alias contains whitespace.
    ///
    /// Chat matching compares only the first whitespace-delimited token of a
    /// message, so `!hug me` could be stored but could never fire.
    static func containsWhitespace(_ token: String) -> Bool {
        token.contains(where: \.isWhitespace)
    }

    /// Validates and canonicalizes a decoded persisted command collection.
    ///
    /// Imports use the same trigger normalization as matching and reject the
    /// ambiguous identities that the editor prevents: empty, overlapping, or
    /// space-containing triggers, duplicate UUIDs, and cooldowns the sliders
    /// cannot represent.
    ///
    /// - Returns: The canonical commands, or `nil` to refuse the whole import
    ///   on any violation.
    static func normalizedForImport(_ commands: [CustomCommand]) -> [CustomCommand]? {
        normalized(commands, repairingLegacyStorage: false)
    }

    /// Canonicalizes commands saved before alias-conflict validation existed.
    ///
    /// Primary triggers win; shadowed, empty, or space-containing legacy
    /// aliases are dropped. A legacy primary trigger with spaces never fired,
    /// so it is repaired rather than failing the whole load (which would wipe
    /// every command): the spaces are removed and the command is turned off so
    /// the streamer can check it. When the repaired trigger is empty or taken,
    /// only that one command is dropped.
    ///
    /// - Returns: The repaired commands, or `nil` when a problem can't be
    ///   repaired (empty trigger, duplicate UUID or primary trigger, invalid
    ///   cooldown).
    static func normalizedForExistingStorage(_ commands: [CustomCommand]) -> [CustomCommand]? {
        normalized(commands, repairingLegacyStorage: true)
    }

    /// Shared implementation of the import and load paths.
    ///
    /// Three passes: claim every clean primary trigger, then repair legacy
    /// spaced triggers into whatever names remain, then normalize aliases.
    /// An alias that collides with any primary trigger (including one
    /// declared later in the array) or with an earlier alias is a conflict.
    ///
    /// - Parameter repairingLegacyStorage: `true` drops or repairs fixable
    ///   problems; `false` (import) rejects the whole collection instead.
    private static func normalized(
        _ commands: [CustomCommand],
        repairingLegacyStorage: Bool
    ) -> [CustomCommand]? {
        var seenIDs: Set<UUID> = []
        var primaryTriggers: Set<String> = []
        // Index of each command whose primary trigger needs a legacy repair.
        var needsRepair: [Int] = []
        var primaries: [String?] = []
        primaries.reserveCapacity(commands.count)

        for (index, command) in commands.enumerated() {
            let primary = normalizeTrigger(command.trigger)
            guard !primary.isEmpty,
                  seenIDs.insert(command.id).inserted,
                  isValidCooldown(command.globalCooldown, in: globalCooldownRange),
                  isValidCooldown(command.userCooldown, in: userCooldownRange) else {
                return nil
            }
            if containsWhitespace(primary) {
                guard repairingLegacyStorage else { return nil }
                needsRepair.append(index)
                primaries.append(nil)
                continue
            }
            guard primaryTriggers.insert(primary).inserted else { return nil }
            primaries.append(primary)
        }

        // Repairs run after every clean trigger is claimed, so a repaired
        // trigger never displaces a command that already worked.
        var disabledByRepair: Set<Int> = []
        for index in needsRepair {
            let repaired = normalizeTrigger(
                String(commands[index].trigger.filter { !$0.isWhitespace })
            )
            guard !repaired.isEmpty, primaryTriggers.insert(repaired).inserted else {
                continue  // Dropped: nothing usable, or the name is taken.
            }
            primaries[index] = repaired
            disabledByRepair.insert(index)
        }

        var seenAliases: Set<String> = []
        var result: [CustomCommand] = []
        result.reserveCapacity(commands.count)

        for (index, original) in commands.enumerated() {
            guard let trigger = primaries[index] else { continue }
            var command = original
            let rawAliases = command.aliases.trimmingCharacters(in: .whitespaces).isEmpty
                ? []
                : command.aliases
                    .split(separator: ",", omittingEmptySubsequences: false)
                    .map { normalizeTrigger(String($0)) }

            var aliases: [String] = []
            for alias in rawAliases {
                let conflicts = alias.isEmpty
                    || containsWhitespace(alias)
                    || primaryTriggers.contains(alias)
                    || !seenAliases.insert(alias).inserted
                if conflicts {
                    guard repairingLegacyStorage else { return nil }
                } else {
                    aliases.append(alias)
                }
            }

            command.trigger = trigger
            command.aliases = aliases
                .map { String($0.dropFirst()) }
                .joined(separator: ", ")
            if disabledByRepair.contains(index) { command.enabled = false }
            result.append(command)
        }

        return result
    }

    /// Whether `value` is finite, inside `range`, and on the ``cooldownStep``
    /// grid (with a small tolerance for floating-point error).
    private static func isValidCooldown(
        _ value: Double,
        in range: ClosedRange<Double>
    ) -> Bool {
        guard value.isFinite, range.contains(value), cooldownStep > 0 else {
            return false
        }
        let stepCount = (value - range.lowerBound) / cooldownStep
        return abs(stepCount - stepCount.rounded()) < 1e-9
    }
}

// MARK: - CustomCommandVariables

/// Live values the renderer can substitute that come from app state rather than
/// the chat message. Fetched fresh per invocation.
nonisolated struct CustomCommandVariables: Sendable {
    /// Substituted for `$song`: "Title by Artist". Empty when no track is
    /// loaded or Music is closed.
    var currentSong: String
    /// Substituted for `$lastsong`, in the same form. Empty when there is no
    /// previous track or Music is closed.
    var lastSong: String

    /// Both values empty. The dispatcher's default before a provider is wired.
    static let empty = CustomCommandVariables(currentSong: "", lastSong: "")

    /// The variables for a now-playing snapshot.
    ///
    /// Plain track names, never the `!song` / `!last` replies: those carry an
    /// emoji, a verb, and a song.link URL, which doubled up inside a reply such
    /// as "Now playing: $song". A paused track is still the current song, as it
    /// is for `!song`. Both are empty while Music is closed, when `!song` and
    /// `!last` refuse too.
    ///
    /// - Parameters:
    ///   - musicOpen: Whether Music.app is running.
    ///   - currentTitle: The loaded track's title, if any.
    ///   - currentArtist: The loaded track's artist, if any.
    ///   - lastTitle: The previous track's title, if any.
    ///   - lastArtist: The previous track's artist, if any.
    static func nowPlaying(
        musicOpen: Bool,
        currentTitle: String?,
        currentArtist: String?,
        lastTitle: String?,
        lastArtist: String?
    ) -> CustomCommandVariables {
        guard musicOpen else { return .empty }
        return CustomCommandVariables(
            currentSong: trackText(title: currentTitle, artist: currentArtist),
            lastSong: trackText(title: lastTitle, artist: lastArtist))
    }

    /// "Title by Artist", the title alone when the artist is blank, or empty
    /// when the title is blank.
    static func trackText(title: String?, artist: String?) -> String {
        let title = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !title.isEmpty else { return "" }
        let artist = artist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return artist.isEmpty ? title : "\(title) by \(artist)"
    }
}

// MARK: - CustomCommandRenderer

/// Pure variable interpolation for custom command responses. No state, no I/O,
/// so it is trivially unit-testable.
///
/// Supported tokens:
/// - `$user` / `$sender`: the sender's display name
/// - `$touser`: the first argument with a leading `@` stripped, else the sender
/// - `$args`: every argument after the trigger, space-joined
/// - `$1` … `$9`: individual arguments (empty when absent)
/// - `$song` / `$lastsong`: current / previous track, as "Title by Artist"
nonisolated enum CustomCommandRenderer {

    /// The whitespace-separated arguments following the trigger token.
    static func arguments(from message: String) -> [String] {
        let parts = message.split(whereSeparator: \.isWhitespace).map(String.init)
        return Array(parts.dropFirst())
    }

    /// Interpolates `template` and truncates to Twitch's 500-char limit.
    ///
    /// Single left-to-right scan, so a substituted value is never re-scanned:
    /// a chatter typing `$song` as an argument gets the literal text back.
    /// Unknown `$` sequences pass through unchanged.
    ///
    /// Chat-injection guard: if the first visible character of the output
    /// comes from a substituted value (every one can come from chat: names,
    /// arguments, and song titles, since viewers pick requested songs) and it
    /// is `!`, `/`, or `.`, leading whitespace is dropped and an invisible
    /// separator (U+2063) is prepended so Twitch and other bots don't treat
    /// the bot's reply as a command. Leading whitespace doesn't hide a command:
    /// the send path and the EventSub echo both trim it away.
    ///
    /// - Parameters:
    ///   - template: The stored response with `$` tokens.
    ///   - sender: Display name used for `$user` / `$sender` (and `$touser` with no args).
    ///   - args: Output of ``arguments(from:)``.
    ///   - vars: Live song values.
    static func render(
        template: String,
        sender: String,
        args: [String],
        vars: CustomCommandVariables
    ) -> String {
        let touser: String = {
            guard let first = args.first else { return sender }
            return first.hasPrefix("@") ? String(first.dropFirst()) : first
        }()

        // Sorted longest-first below so a future token that extends another
        // (say `$user` vs a longer `$username`) matches the longer one. No
        // current token is a prefix of another.
        let named: [(String, String)] = [
            ("$lastsong", vars.lastSong),
            ("$sender", sender),
            ("$touser", touser),
            ("$args", args.joined(separator: " ")),
            ("$song", vars.currentSong),
            ("$user", sender)
        ]
        let orderedTokens = named.sorted { $0.0.count > $1.0.count }
        var output = ""
        var index = template.startIndex
        // Every substituted value can come from chat: names and arguments
        // directly, song titles because viewers pick requested songs.
        /// Whether the first non-whitespace character came from a substituted
        /// value; nil until one is emitted.
        var leadIsSubstituted: Bool?
        while index < template.endIndex {
            if template[index] == "$",
               let (token, value) = orderedTokens.first(where: {
                   template[index...].hasPrefix($0.0)
               }) {
                if leadIsSubstituted == nil, value.contains(where: { !$0.isWhitespace }) {
                    leadIsSubstituted = true
                }
                output += value
                index = template.index(index, offsetBy: token.count)
                continue
            }
            if template[index] == "$",
               template.index(after: index) < template.endIndex,
               let position = template[template.index(after: index)].wholeNumberValue,
               (1...9).contains(position) {
                let next = template.index(after: index)
                let value = position <= args.count ? args[position - 1] : ""
                if leadIsSubstituted == nil, value.contains(where: { !$0.isWhitespace }) {
                    leadIsSubstituted = true
                }
                output += value
                index = template.index(after: next)
                continue
            }
            if leadIsSubstituted == nil, !template[index].isWhitespace { leadIsSubstituted = false }
            output.append(template[index])
            index = template.index(after: index)
        }
        // Only the first visible character decides: a command prefix later in
        // the line is harmless, and literal template text is the streamer's
        // own choice.
        let guarded = leadIsSubstituted == true ? neutralizingLeadingCommand(output) : output
        return guarded.truncatedForChat()
    }

    /// Drops leading whitespace and prepends U+2063 when the first visible
    /// character is `!`, `/`, or `.`; otherwise returns `output` unchanged.
    ///
    /// Dropping the whitespace changes nothing on the wire, since the send path
    /// trims it anyway. U+2063 is not whitespace, so it survives that trim and
    /// ``TwitchChatService/isPotentialCommand(_:)`` rejects the echoed reply.
    private static func neutralizingLeadingCommand(_ output: String) -> String {
        guard let start = output.firstIndex(where: { !$0.isWhitespace }),
              "!/.".contains(output[start]) else { return output }
        return "\u{2063}" + output[start...]
    }
}
