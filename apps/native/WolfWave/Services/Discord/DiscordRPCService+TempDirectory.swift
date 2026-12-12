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

    /// A non-positive pid still means the app is open. Phoenix reports `-1`
    /// while the process is alive. Terminated apps are ignored.
    nonisolated static func visibleProcessID(pid: pid_t, isTerminated: Bool) -> pid_t? {
        guard !isTerminated else { return nil }
        return pid
    }

    /// A running Discord desktop client and which IPC lookup it needs.
    ///
    /// The current app is version 0.x and publishes a process id. Phoenix, the
    /// 2.x beta, often hides that id. WolfWave tries every current client
    /// before any Phoenix client.
    struct DiscordDesktopClient: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case classic
            case phoenix
        }

        var pid: pid_t
        var kind: Kind
    }

    /// Phoenix is 2.x. The shipping desktop app is 0.x. A missing version falls
    /// back to the bundle path, then to whether Launch Services hid the pid.
    nonisolated static func clientKind(
        pid: pid_t,
        bundlePath: String?,
        shortVersion: String?
    ) -> DiscordDesktopClient.Kind {
        if let shortVersion, let major = majorVersion(of: shortVersion) {
            return major >= 2 ? .phoenix : .classic
        }
        if let bundlePath, bundlePath.contains("/phoenix-") { return .phoenix }
        return pid > 0 ? .classic : .phoenix
    }

    nonisolated static func majorVersion(of version: String) -> Int? {
        let token = version.split(whereSeparator: { $0 == "." || $0 == "-" || $0 == "+" }).first
        return token.flatMap { Int($0) }
    }

    /// `…/phoenix-2.0.101321/Discord.app` carries the beta version in the path
    /// when the sandbox cannot read that app's Info.plist.
    nonisolated static func phoenixVersion(in bundlePath: String) -> String? {
        guard let marker = bundlePath.range(of: "phoenix-") else { return nil }
        let version = bundlePath[marker.upperBound...].prefix { $0.isNumber || $0 == "." }
        guard version.contains(where: \.isNumber) else { return nil }
        return String(version)
    }

    nonisolated static func runningDiscordClients() -> [DiscordDesktopClient] {
        let found = discordBundleIDs.flatMap { bundleID in
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .compactMap { app -> DiscordDesktopClient? in
                    guard !app.isTerminated else { return nil }
                    let pid = app.processIdentifier
                    let path = app.bundleURL?.path
                    let version = shortVersion(bundlePath: path)
                    return DiscordDesktopClient(
                        pid: pid,
                        kind: clientKind(pid: pid, bundlePath: path, shortVersion: version)
                    )
                }
        }
        return found.filter { $0.kind == .classic } + found.filter { $0.kind == .phoenix }
    }

    nonisolated static func runningDiscordProcesses() -> [pid_t] {
        runningDiscordClients().map(\.pid)
    }

    /// Current-client directories first, then the Phoenix beta directories.
    ///
    /// `directories` reads one process's own temp variables. Phoenix's pid is
    /// often -1, so `phoenixHostDirectories` is this app's exec-time temp,
    /// which is where that beta creates `discord-ipc-N`.
    nonisolated static func ipcSearchOrder(
        clients: [DiscordDesktopClient],
        directories: (pid_t) -> [String],
        phoenixHostDirectories: [String]
    ) -> [String] {
        let classic = clients.filter { $0.kind == .classic }
        let phoenix = clients.filter { $0.kind == .phoenix }
        var ordered: [String] = []
        for client in classic where client.pid > 0 {
            ordered += directories(client.pid)
        }
        for client in phoenix where client.pid > 0 {
            ordered += directories(client.pid)
        }
        if !clients.isEmpty {
            ordered += phoenixHostDirectories
        }
        return ordered
    }

    private nonisolated static func shortVersion(bundlePath: String?) -> String? {
        guard let bundlePath else { return nil }
        let plist = URL(fileURLWithPath: bundlePath).appending(path: "Contents/Info.plist")
        if let info = NSDictionary(contentsOf: plist),
           let version = info["CFBundleShortVersionString"] as? String,
           !version.isEmpty {
            return version
        }
        return phoenixVersion(in: bundlePath)
    }

    // MARK: - Temp directories

    /// The launcher and the running client can have the same bundle ID. Try
    /// every process and read fresh values after restarts and channel changes.
    ///
    /// Directories to try, Discord's own environment first.
    ///
    /// Phoenix hides its pid, so its `TMPDIR` often cannot be read. Inside the
    /// sandbox, `getenv("TMPDIR")` and `confstr` then point at the container,
    /// and the only remaining candidate was `/tmp`. The exec-time environment
    /// (`KERN_PROCARGS2` on this process, the same view `ps` shows) still has
    /// the host temp `/var/folders/…/T`, which is where `discord-ipc-N` lives.
    nonisolated static func ipcDirectoryOverrides(
        processDirectories: [String],
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String] {
        let keys = ["XDG_RUNTIME_DIR", "TMPDIR", "TMP", "TEMP"]
        let fromEnvironment = keys.compactMap { key -> String? in
            guard let path = environment[key], path.hasPrefix("/"),
                  !path.contains("/Library/Containers/") else { return nil }
            return path
        }
        return processDirectories + fromEnvironment
    }

    nonisolated static func tempDirectoryCandidates(for clients: [DiscordDesktopClient]) -> [String] {
        // Exec-time environment. The sandbox rewrites getenv, not this record.
        let overrides = ipcSearchOrder(
            clients: clients,
            directories: { readIPCDirectories(pid: $0) },
            phoenixHostDirectories: readIPCDirectories(pid: getpid())
        )
        return directoryCandidates(
            overrides: ipcDirectoryOverrides(processDirectories: overrides),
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
