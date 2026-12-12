//
//  DiscordRPCService+TempDirectory.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-10-16.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import AppKit
import Darwin
import Foundation

/// Discord app discovery and Unix socket locations.
extension DiscordRPCService {

    // MARK: - Desktop channels

    static let discordBundleIDs = ["com.hnc.Discord", "com.hnc.DiscordPTB", "com.hnc.DiscordCanary"]

    nonisolated static func runningDiscordProcesses() -> [pid_t] {
        discordBundleIDs.flatMap { bundleID in
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { !$0.isTerminated && $0.processIdentifier > 0 }
                .map(\.processIdentifier)
        }
    }

    // MARK: - Temp directories

    /// The launcher and the running client can have the same bundle ID. Try
    /// every process and read fresh values after restarts and channel changes.
    nonisolated static func tempDirectoryCandidates(for processes: [pid_t]) -> [String] {
        directoryCandidates(
            overrides: processes.flatMap { readIPCDirectories(pid: $0) },
            userDirectory: darwinDirectory(_CS_DARWIN_USER_DIR),
            tempDirectory: darwinDirectory(_CS_DARWIN_USER_TEMP_DIR)
        )
    }

    private nonisolated static func darwinDirectory(_ name: Int32) -> String? {
        let size = confstr(name, nil, 0)
        guard size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        let count = confstr(name, &buffer, size)
        guard count > 0, count <= size else { return nil }
        return String(bytes: buffer.prefix(count - 1).map { UInt8(bitPattern: $0) }, encoding: .utf8)
    }

    /// Foundation can remove /private when a shorter alias exists. The SBPL
    /// rule matches the physical path. Keep it even if realpath cannot stat
    /// the target directory before Discord has finished starting.
    private nonisolated static func canonicalDirectory(_ path: String) -> String {
        if let resolved = realpath(path, nil) {
            defer { free(resolved) }
            if let value = String(validatingCString: resolved) { return value }
        }
        let normalized = URL(fileURLWithPath: path).standardizedFileURL.path
        if normalized.hasPrefix("/var/") || normalized == "/tmp" || normalized.hasPrefix("/tmp/") {
            return "/private" + normalized
        }
        return normalized
    }

    /// Resolve /var to /private/var for the socket entitlement. If process
    /// arguments are inaccessible and the app's temp directory is redirected,
    /// only infer the sibling T directory for the known Darwin .../0 layout.
    nonisolated static func directoryCandidates(
        overrides: [String],
        userDirectory: String?,
        tempDirectory: String?
    ) -> [String] {
        var paths: [String] = []
        func append(_ path: String) {
            guard path.hasPrefix("/") else { return }
            let resolved = canonicalDirectory(path)
            guard !paths.contains(resolved) else { return }
            paths.append(resolved)
        }
        overrides.forEach { append($0) }
        if let tempDirectory, !tempDirectory.contains("/Library/Containers/") {
            append(tempDirectory)
        }
        if let userDirectory {
            let base = URL(fileURLWithPath: userDirectory).standardizedFileURL
            if base.lastPathComponent == "0",
               base.path.hasPrefix("/var/folders/") || base.path.hasPrefix("/private/var/folders/") {
                append(base.deletingLastPathComponent().appendingPathComponent("T").path)
            }
        }
        append("/tmp")
        return paths
    }

    /// A sandbox or process exit can deny this query. Never rely on it alone.
    private nonisolated static func readIPCDirectories(pid discordPID: pid_t) -> [String] {
        guard discordPID > 0 else { return [] }
        // Query the size of the process args buffer
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, discordPID]
        var size: size_t = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else {
            return []
        }

        // Read the process args buffer
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else {
            return []
        }

        return ipcDirectories(fromProcArgs2: Array(buffer.prefix(size)))
    }

    /// Extracts only Discord's IPC directory variables in documented priority order.
    ///
    /// Layout: `[argc: Int32][exec_path\0][\0 padding...][argv[0]\0]...[argv[argc-1]\0][env[0]\0]...[\0]`.
    /// Exactly `argc` argv strings are skipped, including empty or non-UTF-8 ones,
    /// so the environment always starts at the right entry. The environment ends
    /// at the first empty string or the end of the buffer.
    nonisolated static func ipcDirectories(fromProcArgs2 buffer: [UInt8]) -> [String] {
        let header = MemoryLayout<Int32>.size
        guard buffer.count > header else { return [] }
        let argc = buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        guard argc >= 0 else { return [] }

        var index = header
        // exec_path
        while index < buffer.count, buffer[index] != 0 { index += 1 }
        // NUL padding before argv[0]
        while index < buffer.count, buffer[index] == 0 { index += 1 }

        // Skip exactly argc argv strings, empty ones included.
        for _ in 0..<argc {
            guard index < buffer.count else { return [] }
            while index < buffer.count, buffer[index] != 0 { index += 1 }
            index += 1
        }

        // Environment: NUL-terminated strings until an empty one.
        let keys = ["XDG_RUNTIME_DIR", "TMPDIR", "TMP", "TEMP"]
        var paths: [String: String] = [:]
        while index < buffer.count {
            let entryStart = index
            while index < buffer.count, buffer[index] != 0 { index += 1 }
            let entry = buffer[entryStart..<index]
            index += 1
            if entry.isEmpty { break }
            guard let separator = entry.firstIndex(of: 61), // "="
                  let key = String(bytes: entry[..<separator], encoding: .utf8),
                  keys.contains(key),
                  let path = String(bytes: entry[(separator + 1)...], encoding: .utf8),
                  path.hasPrefix("/") else { continue }
            paths[key] = path
        }
        return keys.compactMap { paths[$0] }
    }
}
