import Foundation
import ServiceManagement

public struct ResetSummary: Codable, Sendable, Equatable {
    public var restoredAppIcons: [String]
    public var removedLoginItem: Bool
    public var removedCliBinary: Bool
    public var removedXDGDirs: Bool
    public var failures: [String]

    public var hasFailures: Bool { !failures.isEmpty }

    public init(
        restoredAppIcons: [String] = [],
        removedLoginItem: Bool = false,
        removedCliBinary: Bool = false,
        removedXDGDirs: Bool = false,
        failures: [String] = []
    ) {
        self.restoredAppIcons = restoredAppIcons
        self.removedLoginItem = removedLoginItem
        self.removedCliBinary = removedCliBinary
        self.removedXDGDirs = removedXDGDirs
        self.failures = failures
    }
}

public protocol LoginItemResetting: Sendable {
    func removeLoginItem(recordedInstalled: Bool) async throws -> Bool
}

public struct DefaultLoginItemResetter: LoginItemResetting {
    public init() {}

    public func removeLoginItem(recordedInstalled: Bool) async throws -> Bool {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            return recordedInstalled
        }
        let status = SMAppService.mainApp.status
        guard status == .enabled || status == .requiresApproval || recordedInstalled else {
            return false
        }
        if status == .enabled || status == .requiresApproval {
            try await SMAppService.mainApp.unregister()
        }
        return true
    }
}

public enum SystemResetter {
    public static func resetAll(
        paths: XDGPaths = .shared,
        removeXDGDirs: Bool = false,
        removeCliBinary: Bool = false,
        loginItem: any LoginItemResetting = DefaultLoginItemResetter(),
        restoreAppIcon: (@Sendable (ModifiedAppIconRecord) throws -> Void)? = nil
    ) async -> ResetSummary {
        var summary = ResetSummary()
        var ledger = StateLedger.load(from: paths.stateFile)
        let records = ledger.systemMutations.modifiedAppIcons

        var remainingRecords: [ModifiedAppIconRecord] = []
        for record in records {
            do {
                if let restoreAppIcon {
                    try restoreAppIcon(record)
                } else {
                    AppIconManager.restoreUnsignedBundleIcon(for: record)
                    if FileManager.default.fileExists(atPath: record.appPath) {
                        AppIconManager.removeCustomIconMetadata(forAppAt: record.appPath)
                    }
                    let post = AppIconManager.inspect(appPath: record.appPath)
                    if post.appExists && post.iconFileExists {
                        throw NSError(
                            domain: AppIdentity.bundleIdentifier,
                            code: 1,
                            userInfo: [NSLocalizedDescriptionKey: "Unable to remove custom icon metadata at \(record.appPath)"]
                        )
                    }
                }
                summary.restoredAppIcons.append(record.appPath)
            } catch {
                summary.failures.append("\(record.appPath): \(error.localizedDescription)")
                remainingRecords.append(record)
            }
        }
        ledger.systemMutations.modifiedAppIcons = remainingRecords

        do {
            summary.removedLoginItem = try await loginItem.removeLoginItem(
                recordedInstalled: ledger.systemMutations.loginItemInstalled
            )
            ledger.systemMutations.loginItemInstalled = false
        } catch {
            summary.failures.append("Login item: \(error.localizedDescription)")
        }

        if removeCliBinary {
            let cliPath = ledger.systemMutations.installedCliPath ?? paths.defaultCliInstallURL.path
            if FileManager.default.fileExists(atPath: cliPath) {
                do {
                    try FileManager.default.removeItem(atPath: cliPath)
                    summary.removedCliBinary = true
                    ledger.systemMutations.installedCliPath = nil
                } catch {
                    summary.failures.append("CLI binary: \(error.localizedDescription)")
                }
            }
        }

        if !summary.restoredAppIcons.isEmpty {
            AppIconManager.refreshSystemIconCaches(appPaths: summary.restoredAppIcons)
        }

        if removeXDGDirs && !summary.hasFailures {
            for dir in [paths.configDir, paths.dataDir, paths.stateDir, paths.cacheDir, paths.runtimeDir] {
                try? FileManager.default.removeItem(at: dir)
            }
            summary.removedXDGDirs = true
        } else {
            do {
                try ledger.save(to: paths.stateFile)
            } catch {
                summary.failures.append("State ledger: \(error.localizedDescription)")
            }
            var cfg = AppConfig.load(from: paths.configFile)
            cfg.general.launchAtLogin = false
            try? cfg.save(to: paths.configFile)
        }

        return summary
    }
}
