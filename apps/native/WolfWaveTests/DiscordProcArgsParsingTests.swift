//
//  DiscordProcArgsParsingTests.swift
//  WolfWave
//
//  Created by Nathanial Henniges on 2026-10-15.
//  Copyright © 2026 MrDemonWolf, Inc. All rights reserved.
//

import Foundation
import Testing
@testable import WolfWave

/// `DiscordRPCService.ipcDirectories(fromProcArgs2:)` against crafted `KERN_PROCARGS2` buffers:
/// the environment starts after exactly `argc` argv strings, even when one is empty or
/// not valid UTF-8.
@Suite("Discord KERN_PROCARGS2 parsing")
struct DiscordProcArgsParsingTests {

    // MARK: - Helpers

    /// Builds `[argc][exec_path\0][padding][argv...\0][env...\0][\0]`.
    private func buffer(execPath: String, argv: [[UInt8]], env: [String], padding: Int = 3) -> [UInt8] {
        var bytes = withUnsafeBytes(of: Int32(argv.count)) { Array($0) }
        bytes += Array(execPath.utf8) + [0]
        bytes += [UInt8](repeating: 0, count: padding)
        for arg in argv { bytes += arg + [0] }
        for entry in env { bytes += Array(entry.utf8) + [0] }
        bytes += [0]
        return bytes
    }

    // MARK: - Tests

    @Test("All three macOS channels use the actual bundle IDs, excluding helpers")
    func desktopChannels() {
        #expect(Set(DiscordRPCService.discordBundleIDs) == [
            "com.hnc.Discord", "com.hnc.DiscordPTB", "com.hnc.DiscordCanary"
        ])
    }

    @Test("Phoenix stays open when Launch Services hides its process id")
    func hiddenProcessIDStaysVisible() {
        #expect(DiscordRPCService.visibleProcessID(pid: -1, isTerminated: false) == -1)
        #expect(DiscordRPCService.visibleProcessID(pid: 1075, isTerminated: false) == 1075)
        #expect(DiscordRPCService.visibleProcessID(pid: 1075, isTerminated: true) == nil)
    }

    @Test("The current Discord app is tried before the Phoenix beta")
    func classicClientBeforePhoenix() {
        #expect(
            DiscordRPCService.clientKind(
                pid: 42, bundlePath: "/Applications/Discord.app", shortVersion: "0.0.427"
            ) == .classic
        )
        #expect(
            DiscordRPCService.clientKind(
                pid: -1,
                bundlePath: "/Users/wolf/Library/Application Support/discord/phoenix-2.0.101321/Discord.app",
                shortVersion: "2.0.101321"
            ) == .phoenix
        )
        #expect(DiscordRPCService.phoenixVersion(
            in: "/Users/wolf/Library/Application Support/discord/phoenix-2.0.101321/Discord.app"
        ) == "2.0.101321")
        #expect(DiscordRPCService.clientKind(pid: 9, bundlePath: nil, shortVersion: nil) == .classic)
        #expect(DiscordRPCService.clientKind(pid: -1, bundlePath: nil, shortVersion: nil) == .phoenix)

        let directories = DiscordRPCService.ipcSearchOrder(
            clients: [
                DiscordRPCService.DiscordDesktopClient(pid: -1, kind: .phoenix),
                DiscordRPCService.DiscordDesktopClient(pid: 42, kind: .classic)
            ],
            directories: { pid in pid == 42 ? ["/classic"] : ["/phoenix-process"] },
            phoenixHostDirectories: ["/host-temp"]
        )
        #expect(directories == ["/classic", "/host-temp"])
    }

    @Test("A visible Phoenix process id is read before the host temp fallback")
    func visiblePhoenixDirectoriesPrecedeHostTemp() {
        let directories = DiscordRPCService.ipcSearchOrder(
            clients: [
                DiscordRPCService.DiscordDesktopClient(pid: 42, kind: .classic),
                DiscordRPCService.DiscordDesktopClient(pid: 99, kind: .phoenix)
            ],
            directories: { pid in pid == 42 ? ["/classic"] : ["/phoenix-process"] },
            phoenixHostDirectories: ["/host-temp"]
        )
        #expect(directories == ["/classic", "/phoenix-process", "/host-temp"])
    }

    @Test("A shared temp folder keeps the current app's socket, then accepts any peer")
    func classicPeerWinsSharedDirectory() {
        let classic: Set<pid_t> = [42]
        #expect(DiscordRPCService.acceptsIPCPeer(42, classicPIDs: classic, requireClassicPeer: true))
        #expect(DiscordRPCService.acceptsIPCPeer(99, classicPIDs: classic, requireClassicPeer: true) == false)
        #expect(DiscordRPCService.acceptsIPCPeer(nil, classicPIDs: classic, requireClassicPeer: true) == false)
        #expect(DiscordRPCService.acceptsIPCPeer(99, classicPIDs: classic, requireClassicPeer: false))
    }

    @Test("A hidden Discord pid still searches the host temp from our environment")
    func hostTempFromOurEnvironment() {
        let overrides = DiscordRPCService.ipcDirectoryOverrides(
            processDirectories: [],
            environment: [
                "TMPDIR": "/var/folders/qn/example/T/",
                "TMP": "/Users/wolf/Library/Containers/app/Data/tmp",
                "TEMP": "relative"
            ]
        )
        let paths = DiscordRPCService.directoryCandidates(
            overrides: overrides,
            userDirectory: "/Users/wolf/Library/Containers/app/Data",
            tempDirectory: "/Users/wolf/Library/Containers/app/Data/tmp/"
        )
        #expect(paths.first == "/private/var/folders/qn/example/T")
        #expect(paths.contains("/Users/wolf/Library/Containers/app/Data/tmp") == false)
    }

    @Test("IPC directories follow Discord priority regardless of environment ordering")
    func directoryPriority() {
        let bytes = buffer(execPath: "/Discord", argv: [Array("Discord".utf8)], env: [
            "TEMP=/fourth", "TMP=/third", "TMPDIR=/second", "XDG_RUNTIME_DIR=/first"
        ])
        #expect(DiscordRPCService.ipcDirectories(fromProcArgs2: bytes) ==
            ["/first", "/second", "/third", "/fourth"])
    }

    @Test("Empty and relative overrides cannot mask an absolute directory")
    func invalidOverrides() {
        let bytes = buffer(execPath: "/Discord", argv: [Array("Discord".utf8)], env: [
            "XDG_RUNTIME_DIR=", "TMPDIR=relative", "TMP=/safe"
        ])
        #expect(DiscordRPCService.ipcDirectories(fromProcArgs2: bytes) == ["/safe"])
    }

    @Test("The canonical socket path keeps the /private prefix required by the sandbox")
    func canonicalHostDirectory() {
        let paths = DiscordRPCService.directoryCandidates(
            overrides: ["/var/folders/ab/xyz/T/"], userDirectory: nil,
            tempDirectory: "/private/var/folders/ab/xyz/T"
        )
        #expect(paths == ["/private/var/folders/ab/xyz/T", "/private/tmp"])
    }

    @Test("The sandbox can use the host temp directory even if process arguments are unavailable")
    func hostDirectoryFallback() {
        let paths = DiscordRPCService.directoryCandidates(
            overrides: ["/tmp/", "/private/tmp"],
            userDirectory: "/private/var/folders/ab/xyz/0/",
            tempDirectory: "/Users/wolf/Library/Containers/app/Data/tmp/"
        )
        #expect(paths.first == "/private/tmp")
        #expect(paths.filter { $0 == "/private/tmp" }.count == 1)
        #expect(paths.contains("/private/var/folders/ab/xyz/T"))
        #expect(!paths.contains("/Users/wolf/Library/Containers/app/Data/tmp"))
    }

    @Test("Reads TMPDIR when it is the first environment entry")
    func readsFirstEnvironmentEntry() {
        let bytes = buffer(
            execPath: "/Applications/Discord.app/Contents/MacOS/Discord",
            argv: [Array("Discord".utf8)],
            env: ["TMPDIR=/var/folders/ab/xyz/T/", "HOME=/Users/wolf"])
        #expect(DiscordRPCService.ipcDirectories(fromProcArgs2: bytes).first == "/var/folders/ab/xyz/T/")
    }

    @Test("An empty argv entry does not shift where the environment starts")
    func emptyArgvEntry() {
        let bytes = buffer(
            execPath: "/Applications/Discord.app/Contents/MacOS/Discord",
            argv: [Array("Discord".utf8), [], Array("--flag".utf8)],
            env: ["TMPDIR=/var/folders/cd/abc/T/", "PATH=/usr/bin"])
        #expect(DiscordRPCService.ipcDirectories(fromProcArgs2: bytes).first == "/var/folders/cd/abc/T/")
    }

    @Test("A non-UTF-8 argv entry does not shift where the environment starts")
    func nonUTF8ArgvEntry() {
        let bytes = buffer(
            execPath: "/Applications/Discord.app/Contents/MacOS/Discord",
            argv: [Array("Discord".utf8), [0xFF, 0xFE]],
            env: ["TMPDIR=/var/folders/ef/def/T/"])
        #expect(DiscordRPCService.ipcDirectories(fromProcArgs2: bytes).first == "/var/folders/ef/def/T/")
    }

    @Test("An argv string that looks like TMPDIR is not read as the environment")
    func argvLookalikeIgnored() {
        let bytes = buffer(
            execPath: "/Discord",
            argv: [Array("Discord".utf8), Array("TMPDIR=/wrong".utf8)],
            env: ["TMPDIR=/right"])
        #expect(DiscordRPCService.ipcDirectories(fromProcArgs2: bytes).first == "/right")
    }

    @Test("Strings after the environment terminator are not read")
    func stopsAtEnvironmentTerminator() {
        var bytes = buffer(execPath: "/Discord", argv: [Array("Discord".utf8)], env: ["HOME=/Users/wolf"])
        bytes += Array("TMPDIR=/apple-string".utf8) + [0]
        #expect(DiscordRPCService.ipcDirectories(fromProcArgs2: bytes).isEmpty)
    }

    /// Little-endian `argc` header followed by `rest`.
    private static func header(_ argc: Int32, _ rest: [UInt8]) -> [UInt8] {
        let argcBytes: [UInt8] = withUnsafeBytes(of: argc) { Array($0) }
        return argcBytes + rest
    }

    private static let malformedBuffers: [[UInt8]] = [
        [],
        [1, 0, 0],
        header(-1, Array("/Discord".utf8) + [0]),
        header(5, Array("/Discord".utf8) + [0, 0, 0x61, 0])
    ]

    @Test("Malformed buffers return nil", arguments: malformedBuffers)
    func malformed(bytes: [UInt8]) {
        #expect(DiscordRPCService.ipcDirectories(fromProcArgs2: bytes).isEmpty)
    }
}
