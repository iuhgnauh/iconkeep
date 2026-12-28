import Foundation
import Testing
@testable import IconKeepCore

@Suite("IconKeepCoreTests", .serialized)
struct IconKeepCoreTests {
    private func makeSandbox() throws -> (base: URL, paths: XDGPaths) {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("iconkeep-core-\(UUID().uuidString)", isDirectory: true)
        let paths = XDGPaths(
            configDir: base.appendingPathComponent("cfg"),
            dataDir: base.appendingPathComponent("data"),
            stateDir: base.appendingPathComponent("state"),
            cacheDir: base.appendingPathComponent("cache"),
            runtimeDir: base.appendingPathComponent("run")
        )
        try paths.ensureDirectoriesExist()
        return (base, paths)
    }

    @Test func xdgPathsHonorEnvironmentOverrides() {
        let paths = XDGPaths(environment: [
            "XDG_CONFIG_HOME": "/tmp/ik-cfg",
            "XDG_DATA_HOME": "/tmp/ik-data",
            "XDG_STATE_HOME": "/tmp/ik-state",
            "XDG_CACHE_HOME": "/tmp/ik-cache",
            "XDG_RUNTIME_DIR": "/tmp/ik-run"
        ])
        #expect(paths.configFile.path == "/tmp/ik-cfg/iconkeep/config.json")
        #expect(paths.iconsDir.path == "/tmp/ik-data/iconkeep/icons")
        #expect(paths.stateFile.path == "/tmp/ik-state/iconkeep/state.json")
        #expect(paths.rpcSocketURL.path == "/tmp/ik-run/iconkeep/iconkeep.sock")
    }

    @Test func defaultConfigKeepsCompatibilityOptionsOptIn() throws {
        let (base, paths) = try makeSandbox()
        defer { try? FileManager.default.removeItem(at: base) }

        let cfg = AppConfig.load(from: paths.configFile)
        #expect(cfg.icons.autoHeal == true)
        #expect(cfg.icons.deepCompatibility == false)
        #expect(cfg.general.appearance == "system")
    }

    @Test func backupArchiveExportsAndLoadsManifest() throws {
        let (base, paths) = try makeSandbox()
        defer { try? FileManager.default.removeItem(at: base) }

        let iconFile = paths.iconsDir.appendingPathComponent("Demo.png")
        let payload = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        try payload.write(to: iconFile)

        var ledger = StateLedger()
        AppIconManager.recordModifiedIcon(
            appPath: "/Applications/Demo.app",
            iconSourcePath: iconFile.path,
            ledger: &ledger
        )

        let exportDir = base.appendingPathComponent("backup", isDirectory: true)
        let summary = try IconBackupArchive.exportBackup(to: exportDir, ledger: ledger, paths: paths)
        #expect(summary.exportedCount == 1)
        #expect(summary.skippedMissingSource.isEmpty)

        let manifest = try IconBackupArchive.loadManifest(from: exportDir)
        #expect(manifest.entries.count == 1)
        #expect(manifest.entries[0].appPath == "/Applications/Demo.app")
        let assetURL = try #require(IconBackupArchive.resolvedAssetURL(for: manifest.entries[0], in: exportDir))
        #expect(try Data(contentsOf: assetURL) == payload)
    }

    @Test func commandDispatcherHandlesSettingsStatusAndMissingApps() async throws {
        let (base, paths) = try makeSandbox()
        defer { try? FileManager.default.removeItem(at: base) }

        let dispatcher = CommandDispatcher(paths: paths)
        let setResp = await dispatcher.dispatch(RPCRequest(
            method: "settings.set",
            params: [
                "autoHeal": AnyCodable(false),
                "deepCompatibility": AnyCodable(true),
                "appearance": AnyCodable("dark")
            ]
        ))
        #expect(setResp.error == nil)
        #expect(setResp.result?.dictionaryValue?["autoHeal"]?.boolValue == false)
        #expect(setResp.result?.dictionaryValue?["deepCompatibility"]?.boolValue == true)

        try StateLedger.mutate(at: paths.stateFile) { ledger in
            AppIconManager.recordModifiedIcon(
                appPath: base.appendingPathComponent("Vanished.app").path,
                iconSourcePath: base.appendingPathComponent("missing.png").path,
                ledger: &ledger
            )
        }

        let healResp = await dispatcher.dispatch(RPCRequest(method: "icon.heal", params: [:]))
        #expect(healResp.error == nil)
        let missingApps = healResp.result?.dictionaryValue?["missingApps"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let failed = healResp.result?.dictionaryValue?["failed"]?.arrayValue?.compactMap(\.stringValue) ?? []
        #expect(missingApps.count == 1)
        #expect(failed.isEmpty)
    }

    @Test func ghosttyConfigSyncUpdatesAndCleansUpOnlyWhenCalled() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("iconkeep-ghostty-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let configFile = base.appendingPathComponent("config")
        try "font-size = 14\n".write(to: configFile, atomically: true, encoding: .utf8)

        AppIconManager.syncGhosttyRuntimeIconConfig(
            forAppAt: "/Applications/Ghostty.app",
            iconSourcePath: "/tmp/custom.png",
            configDir: base
        )
        let applied = try String(contentsOf: configFile, encoding: .utf8)
        #expect(applied.contains("macos-icon = custom"))
        #expect(applied.contains("macos-custom-icon = \"/tmp/custom.png\""))

        AppIconManager.syncGhosttyRuntimeIconConfig(
            forAppAt: "/Applications/Ghostty.app",
            iconSourcePath: nil,
            configDir: base
        )
        let restored = try String(contentsOf: configFile, encoding: .utf8)
        #expect(!restored.contains("macos-custom-icon"))
        #expect(restored.contains("font-size = 14"))
    }

    @Test func kittyRuntimeIconSyncWritesValidICNSAndCleansUpOnRestore() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("iconkeep-kitty-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }

        var validICNS = Data("icns".utf8)
        validICNS.append(contentsOf: [0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])

        AppIconManager.syncKittyRuntimeIcon(
            forAppAt: "/Applications/kitty.app",
            icnsData: validICNS,
            configDir: base
        )
        let target = base.appendingPathComponent("kitty.app.icns")
        #expect(try Data(contentsOf: target) == validICNS)

        AppIconManager.syncKittyRuntimeIcon(
            forAppAt: "/Applications/kitty.app",
            icnsData: nil,
            configDir: base
        )
        #expect(!FileManager.default.fileExists(atPath: target.path))
    }
}
