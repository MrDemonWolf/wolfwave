//
//  SettingsBackupCoder.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-06-02.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation

/// Pure, dependency-free core of the settings backup feature.
///
/// Everything here is testable without touching UserDefaults, Keychain, the file
/// system, or the network. Callers pass in a plain `[String: Any]` snapshot and
/// receive a `SettingsBackup`, or pass a decoded backup plus the user's import
/// choices and receive an `ApplyPlan` describing exactly what to write. The
/// `@MainActor` `SettingsBackupService` adapter does the impure work around it.
nonisolated struct SettingsBackupCoder {

    // MARK: - Errors

    /// Why an import file could not be used.
    enum BackupError: Error, Equatable {
        /// The bytes were not valid JSON / not a readable backup object.
        case notReadable
        /// Valid JSON, but not a WolfWave settings backup (wrong `format`).
        case notWolfWaveFile
        /// A schema value below the first supported on-disk format.
        case unsupportedOlderSchema(Int)
        /// A backup written by a newer WolfWave with an unsupported schema.
        case unsupportedNewerSchema(Int)
        /// The selected backup exceeds the supported file size.
        case tooLarge
    }

    // MARK: - Import Choices & Plan

    /// The user's per-integration decisions from the import review sheet.
    struct ImportChoices: Equatable {
        /// Restore the Twitch channel and prompt a re-sign-in on import.
        var reconnectTwitch: Bool
        /// Restore the keys in `localSharingKeys` (server switches, ports,
        /// update channel, diagnostics sharing). Off in the import sheet by
        /// default, so a backup from another Mac does not open network ports or
        /// change update and sharing choices on this one unless asked.
        var includeLocalSharingSettings: Bool

        /// Defaults restore every portable preference and skip Twitch.
        init(reconnectTwitch: Bool = false, includeLocalSharingSettings: Bool = true) {
            self.reconnectTwitch = reconnectTwitch
            self.includeLocalSharingSettings = includeLocalSharingSettings
        }

        /// What the import sheet starts with, and what iCloud sync always uses:
        /// no Twitch reconnect and no local sharing or server settings.
        static let reviewDefault = ImportChoices(
            reconnectTwitch: false, includeLocalSharingSettings: false)
    }

    /// A fully resolved description of what an import will change. The adapter
    /// applies this; it performs no I/O itself, so it is unit-testable.
    struct ApplyPlan: Equatable {
        /// Portable preference writes (key -> value).
        var set: [String: BackupValue]
        /// Whether to restore Twitch identity and trigger re-auth.
        var reconnectTwitch: Bool
        /// Twitch channel name to restore, when reconnecting.
        var twitchChannelName: String?
        /// Count of backup keys ignored because they are non-exportable, unknown,
        /// or fail validation. Surfaced for transparency, never applied.
        var ignoredKeyCount: Int
    }

    // MARK: - Encode / Decode

    /// Pretty-printed with sorted keys so a backup is readable and diffs
    /// cleanly; ISO-8601 dates match the shared decoder.
    private var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    // Shares the app-wide ISO-8601 decoder instead of allocating a fresh one
    // with the same config on every access.
    private var decoder: JSONDecoder { JSONCoders.camelCase }

    /// Builds a backup from a UserDefaults snapshot.
    ///
    /// - Parameters:
    ///   - snapshot: Raw `key -> value` pairs (typically from UserDefaults).
    ///   - exportablePreferences: Portable keys and their value validation rules.
    ///   - twitchChannelName: Connected channel name, if any (non-secret).
    ///   - appVersion: Marketing version stamped into the file.
    ///   - appBuild: Build number stamped into the file.
    ///   - exportedAt: Creation timestamp.
    ///
    /// Keys outside `exportablePreferences`, unsupported value shapes, and
    /// values that fail their preference rule are silently skipped.
    func makeBackup(
        snapshot: [String: Any],
        exportablePreferences: [AppConstants.UserDefaults.ExportablePreference],
        twitchChannelName: String?,
        appVersion: String,
        appBuild: String,
        exportedAt: Date
    ) -> SettingsBackup {
        let schema = Dictionary(
            uniqueKeysWithValues: exportablePreferences.map { ($0.key, $0.rule) }
        )
        var settings: [String: BackupValue] = [:]
        for (key, raw) in snapshot {
            guard
                let rule = schema[key],
                let value = BackupValue.make(from: raw),
                let normalizedValue = normalizedValue(
                    value,
                    by: rule,
                    normalizingLegacyStorage: true
                )
            else { continue }
            settings[key] = normalizedValue
        }

        let twitch = twitchChannelName
            .flatMap(TwitchChatService.normalizedChannelName)
            .map { SettingsBackup.Integrations.Twitch(channelName: $0) }

        return SettingsBackup(
            format: SettingsBackup.currentFormat,
            schemaVersion: SettingsBackup.currentSchemaVersion,
            appVersion: appVersion,
            appBuild: appBuild,
            exportedAt: exportedAt,
            settings: settings,
            integrations: SettingsBackup.Integrations(twitch: twitch)
        )
    }

    /// Serializes a backup to pretty-printed JSON `Data`.
    ///
    /// - Throws: `EncodingError` from `JSONEncoder` (not expected for this shape).
    func encode(_ backup: SettingsBackup) throws -> Data {
        try encoder.encode(backup)
    }

    /// Decodes and validates backup `Data`.
    ///
    /// Order of checks: readable JSON object -> WolfWave `format` -> supported
    /// schema -> full decode. This lets callers show a precise message
    /// ("not a WolfWave file" vs "made by a newer version" vs "unreadable").
    ///
    /// The Twitch channel name is re-normalized on the way in; a hand-edited
    /// name that fails normalization drops the Twitch marker rather than
    /// failing the whole import. Setting values are not validated here; that
    /// happens in ``makeApplyPlan(backup:choices:exportablePreferences:)``.
    ///
    /// - Throws: ``BackupError`` (`notReadable`, `notWolfWaveFile`,
    ///   `unsupportedOlderSchema`, `unsupportedNewerSchema`). Every full-decode
    ///   failure is reported as `notReadable`.
    func decode(_ data: Data) throws -> SettingsBackup {
        // Cheap header probe first so format/version errors beat a generic
        // decode failure when optional fields are missing or reordered.
        struct Header: Decodable {
            var format: String
            var schemaVersion: Int
        }
        guard let header = try? decoder.decode(Header.self, from: data) else {
            throw BackupError.notReadable
        }
        guard header.format == SettingsBackup.currentFormat else {
            throw BackupError.notWolfWaveFile
        }
        guard header.schemaVersion >= 1 else {
            throw BackupError.unsupportedOlderSchema(header.schemaVersion)
        }
        guard header.schemaVersion <= SettingsBackup.currentSchemaVersion else {
            throw BackupError.unsupportedNewerSchema(header.schemaVersion)
        }
        do {
            var backup = try decoder.decode(SettingsBackup.self, from: data)
            if let rawChannel = backup.integrations.twitch?.channelName {
                backup.integrations.twitch = TwitchChatService.normalizedChannelName(rawChannel)
                    .map { SettingsBackup.Integrations.Twitch(channelName: $0) }
            }
            return backup
        } catch {
            throw BackupError.notReadable
        }
    }

    // MARK: - Apply Planning

    /// Returns a validated and canonicalized backup value for a schema rule.
    ///
    /// This is the sole validator used for export, import preview, and apply.
    /// Hand-edited backups therefore cannot exploit type bridging in
    /// `UserDefaults` or install unknown raw values for a picker-backed enum.
    ///
    /// - Parameters:
    ///   - value: The tagged value from the snapshot or backup file.
    ///   - rule: The key's validation rule. A value of the wrong type for the
    ///     rule is rejected, never coerced.
    ///   - normalizingLegacyStorage: `true` on export, where the input is this
    ///     install's own storage: custom commands go through
    ///     `CustomCommand.normalizedForExistingStorage` (repairs legacy triggers,
    ///     as a load would). `false` on import, which uses the stricter
    ///     `normalizedForImport` and rejects the whole value instead.
    /// - Returns: The value to store (re-encoded for `data` rules), or `nil` to
    ///   skip the key.
    private func normalizedValue(
        _ value: BackupValue,
        by rule: AppConstants.UserDefaults.ExportedValueRule,
        normalizingLegacyStorage: Bool = false
    ) -> BackupValue? {
        switch (rule, value) {
        case (.bool, .bool):
            return value
        case (.int(let domain), .int(let integer)):
            switch domain {
            case .values(let values):
                return values.contains(integer) ? value : nil
            case .zeroOrRange(let range):
                return integer == 0 || range.contains(integer) ? value : nil
            }
        case (.double(let domain), .double(let number)):
            guard number.isFinite, domain.range.contains(number), domain.step > 0 else {
                return nil
            }
            // Must land on a slider step (within floating-point noise), so a
            // hand-edited value can't sit between the control's tick marks.
            let stepCount = (number - domain.range.lowerBound) / domain.step
            return abs(stepCount - stepCount.rounded()) < 1e-9 ? value : nil
        case (.string(let allowedValues, let maxLength), .string(let string)):
            guard string.count <= maxLength,
                  allowedValues?.contains(string) ?? true else { return nil }
            return value
        case (.httpsURL(let maxLength), .string(let string)):
            guard let url = Preferences.normalizedHTTPSURL(string, maxLength: maxLength) else { return nil }
            return .string(url)
        case (.stringList(let allowedValues), .string(let string)):
            let values = string
                .split(separator: ",", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard !values.isEmpty,
                  values.allSatisfy({ !$0.isEmpty && allowedValues.contains($0) }) else {
                return nil
            }
            return value
        case (.data(let format), .data(let data)):
            switch format {
            case .customCommands:
                // Size caps bound the work a hostile file can cause before the
                // per-command validation runs.
                guard let decoded = try? JSONCoders.default.decode([CustomCommand].self, from: data),
                      decoded.count <= 100,
                      decoded.allSatisfy({
                          $0.trigger.count <= 64
                              && $0.response.chatLength <= AppConstants.Twitch.maxMessageLength
                              && $0.aliases.count <= 256
                      }),
                      let normalized = normalizingLegacyStorage
                        ? CustomCommand.normalizedForExistingStorage(decoded)
                        : CustomCommand.normalizedForImport(decoded),
                      let encoded = try? JSONCoders.defaultEncoder.encode(normalized) else {
                    return nil
                }
                return .data(encoded)
            case .songRequestBlocklist:
                guard let decoded = try? JSONCoders.camelCase.decode([BlocklistItem].self, from: data),
                      decoded.count <= 500,
                      decoded.allSatisfy({ $0.value.count <= 256 }),
                      let normalized = BlocklistItem.normalizedForImport(decoded),
                      let encoded = try? JSONCoders.camelCaseEncoder.encode(normalized) else {
                    return nil
                }
                return .data(encoded)
            }
        default:
            return nil
        }
    }

    /// Resolves a backup plus the user's choices into an `ApplyPlan`.
    ///
    /// Merge semantics: only keys in `backup.settings` that are also in
    /// `exportablePreferences` are written. Account-linked and unknown keys are
    /// ignored, as are values rejected by the centralized validation schema.
    /// No key is ever removed, so an import never wipes unrelated settings.
    /// Twitch is restored only when `choices.reconnectTwitch` is set and the
    /// backup actually had a Twitch channel.
    func makeApplyPlan(
        backup: SettingsBackup,
        choices: ImportChoices,
        exportablePreferences: [AppConstants.UserDefaults.ExportablePreference]
    ) -> ApplyPlan {
        let schema = Dictionary(
            uniqueKeysWithValues: exportablePreferences.map { ($0.key, $0.rule) }
        )
        var set: [String: BackupValue] = [:]
        var ignored = 0
        for (key, value) in backup.settings {
            if !choices.includeLocalSharingSettings,
               Self.localSharingKeys.contains(key) {
                ignored += 1
            } else if let rule = schema[key], let normalizedValue = normalizedValue(value, by: rule) {
                set[key] = normalizedValue
            } else {
                ignored += 1
            }
        }

        var reconnectTwitch = false
        var twitchChannelName: String?
        if choices.reconnectTwitch,
           let twitch = backup.integrations.twitch,
           let channelName = TwitchChatService.normalizedChannelName(twitch.channelName) {
            reconnectTwitch = true
            twitchChannelName = channelName
        }

        return ApplyPlan(
            set: set,
            reconnectTwitch: reconnectTwitch,
            twitchChannelName: twitchChannelName,
            ignoredKeyCount: ignored
        )
    }

    /// Keys that open network listeners or change what leaves this Mac
    /// (update feed, diagnostics). Skipped unless
    /// ``ImportChoices/includeLocalSharingSettings`` is on, and counted in
    /// `ignoredKeyCount` when skipped.
    static let localSharingKeys: Set<String> = [
        AppConstants.UserDefaults.shareDiagnosticsEnabled,
        AppConstants.UserDefaults.updateChannel,
        AppConstants.UserDefaults.updateCheckEnabled,
        AppConstants.UserDefaults.websocketEnabled,
        AppConstants.UserDefaults.widgetHTTPEnabled,
        AppConstants.UserDefaults.streamDeckControlEnabled,
        AppConstants.UserDefaults.websocketServerPort,
        AppConstants.UserDefaults.widgetPort
    ]

    /// How many portable preferences a backup would restore (for the import
    /// review summary). Uses the same validation as apply so the preview can
    /// never promise a preference that import will reject.
    ///
    /// Counts with ``ImportChoices/reviewDefault`` unless told otherwise, so
    /// local-sharing keys are left out, matching the sheet's initial toggles.
    func restorableCount(
        backup: SettingsBackup,
        choices: ImportChoices = .reviewDefault,
        exportablePreferences: [AppConstants.UserDefaults.ExportablePreference]
    ) -> Int {
        makeApplyPlan(
            backup: backup,
            choices: choices,
            exportablePreferences: exportablePreferences
        ).set.count
    }

    /// Compares only preferences iCloud can apply. Older payloads may still
    /// contain settings that have since become local-only.
    static func syncedSettings(_ settings: [String: BackupValue]) -> [String: BackupValue] {
        settings.filter { key, _ in
            AppConstants.UserDefaults.exportRule(for: key) != nil && !localSharingKeys.contains(key)
        }
    }
}
