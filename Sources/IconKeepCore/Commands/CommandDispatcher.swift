import Foundation

public struct CommandHooks: Sendable {
    public var onOpenUI: (@Sendable () async -> Void)?
    public var onOpenSettings: (@Sendable () async -> Void)?
    public var onQuit: (@Sendable () async -> Void)?
    public var onReloadConfig: (@Sendable () async -> Void)?
    public var onSetAppIcon: (@Sendable (String, String) async throws -> Void)?
    public var onRestoreAppIcon: (@Sendable (String) async throws -> Void)?
    public var onHealAppIcon: (@Sendable (String, String) async throws -> Void)?
    public var onImportBackup: (@Sendable (URL) async throws -> IconBackupImportSummary)?

    public init(
        onOpenUI: (@Sendable () async -> Void)? = nil,
        onOpenSettings: (@Sendable () async -> Void)? = nil,
        onQuit: (@Sendable () async -> Void)? = nil,
        onReloadConfig: (@Sendable () async -> Void)? = nil,
        onSetAppIcon: (@Sendable (String, String) async throws -> Void)? = nil,
        onRestoreAppIcon: (@Sendable (String) async throws -> Void)? = nil,
        onHealAppIcon: (@Sendable (String, String) async throws -> Void)? = nil,
        onImportBackup: (@Sendable (URL) async throws -> IconBackupImportSummary)? = nil
    ) {
        self.onOpenUI = onOpenUI
        self.onOpenSettings = onOpenSettings
        self.onQuit = onQuit
        self.onReloadConfig = onReloadConfig
        self.onSetAppIcon = onSetAppIcon
        self.onRestoreAppIcon = onRestoreAppIcon
        self.onHealAppIcon = onHealAppIcon
        self.onImportBackup = onImportBackup
    }
}

public final class CommandDispatcher: Sendable {
    public let paths: XDGPaths
    public let hooks: CommandHooks

    public init(
        paths: XDGPaths = .shared,
        hooks: CommandHooks = CommandHooks()
    ) {
        self.paths = paths
        self.hooks = hooks
    }

    public func dispatch(_ request: RPCRequest) async -> RPCResponse {
        let params = request.params ?? [:]
        do {
            let result: AnyCodable
            switch request.method {
            case "status":
                result = handleStatus()
            case "ui.open":
                if params["settings"]?.boolValue == true {
                    await hooks.onOpenSettings?()
                } else {
                    await hooks.onOpenUI?()
                }
                result = AnyCodable(["opened": AnyCodable(true)])
            case "app.quit":
                await hooks.onQuit?()
                result = AnyCodable(["quitting": AnyCodable(true)])
            case "icon.verify":
                result = handleIconVerify()
            case "icon.heal":
                result = try await handleIconHeal(params)
            case "icon.set":
                result = try await handleIconSet(params)
            case "icon.restore":
                result = try await handleIconRestore(params)
            case "icon.export":
                result = try handleIconExport(params)
            case "icon.import":
                result = try await handleIconImport(params)
            case "settings.set":
                result = try await handleSettingsSet(params)
            case "reset":
                result = await handleReset(params)
            default:
                return RPCResponse(
                    id: request.id,
                    error: RPCError(code: RPCErrorCode.methodNotFound, message: "Unknown method '\(request.method)'")
                )
            }
            return RPCResponse(id: request.id, result: result)
        } catch let rpcErr as RPCError {
            return RPCResponse(id: request.id, error: rpcErr)
        } catch {
            return RPCResponse(
                id: request.id,
                error: RPCError(code: RPCErrorCode.internalError, message: error.localizedDescription)
            )
        }
    }

    private func handleStatus() -> AnyCodable {
        let cfg = AppConfig.load(from: paths.configFile)
        let ledger = StateLedger.load(from: paths.stateFile)
        let statuses = AppIconManager.verifyAll(
            ledger: ledger,
            checkUnsignedBundleIcon: cfg.icons.deepCompatibility
        )
        let healthyCount = statuses.filter(\.isHealthy).count
        let missingCount = statuses.filter { !$0.appExists }.count
        let brokenCount = statuses.filter { $0.appExists && !$0.isHealthy }.count
        return AnyCodable([
            "version": AnyCodable(AppIdentity.version),
            "managedIcons": AnyCodable(statuses.count),
            "healthyIcons": AnyCodable(healthyCount),
            "brokenIcons": AnyCodable(brokenCount),
            "missingApps": AnyCodable(missingCount),
            "autoHeal": AnyCodable(cfg.icons.autoHeal),
            "deepCompatibility": AnyCodable(cfg.icons.deepCompatibility),
            "appearance": AnyCodable(cfg.general.appearance),
            "language": AnyCodable(cfg.general.language)
        ])
    }

    private func handleIconVerify() -> AnyCodable {
        let cfg = AppConfig.load(from: paths.configFile)
        let ledger = StateLedger.load(from: paths.stateFile)
        let statuses = AppIconManager.verifyAll(
            ledger: ledger,
            checkUnsignedBundleIcon: cfg.icons.deepCompatibility
        )
        let items = statuses.map { st in
            AnyCodable([
                "appPath": AnyCodable(st.appPath),
                "iconSourcePath": AnyCodable(st.iconSourcePath),
                "appExists": AnyCodable(st.appExists),
                "iconFileExists": AnyCodable(st.iconFileExists),
                "hasResourceFork": AnyCodable(st.hasResourceFork),
                "hasFinderCustomFlag": AnyCodable(st.hasFinderCustomFlag),
                "bundleIconSynced": AnyCodable(st.bundleIconSynced),
                "isHealthy": AnyCodable(st.isHealthy)
            ])
        }
        return AnyCodable(["icons": AnyCodable(items)])
    }

    private func handleIconHeal(_ params: [String: AnyCodable]) async throws -> AnyCodable {
        let cfg = AppConfig.load(from: paths.configFile)
        let ledger = StateLedger.load(from: paths.stateFile)
        let refresh = params["refresh"]?.boolValue ?? false
        let filterApp = params["app"]?.stringValue.map { URL(fileURLWithPath: XDGPaths.expandTilde($0)).standardizedFileURL.path }

        let records = ledger.systemMutations.modifiedAppIcons.filter { rec in
            guard let filterApp else { return true }
            return rec.appPath == filterApp
        }

        var repaired: [String] = []
        var missingApps: [String] = []
        var missingSources: [String] = []
        var failed: [String] = []

        for record in records {
            let status = AppIconManager.inspect(
                record: record,
                checkUnsignedBundleIcon: cfg.icons.deepCompatibility
            )
            guard status.appExists else {
                missingApps.append(record.appPath)
                continue
            }
            if status.isHealthy { continue }

            if status.iconFileExists && status.hasResourceFork && !status.hasFinderCustomFlag && status.bundleIconSynced {
                if AppIconManager.healFinderFlagIfNeeded(appPath: record.appPath),
                   AppIconManager.inspect(record: record, checkUnsignedBundleIcon: cfg.icons.deepCompatibility).isHealthy {
                    if cfg.icons.deepCompatibility {
                        AppIconManager.syncGhosttyRuntimeIconConfig(forAppAt: record.appPath, iconSourcePath: record.iconSourcePath)
                    }
                    repaired.append(record.appPath)
                    continue
                }
            }

            guard let source = AppIconManager.resolveIconSourcePath(
                forAppAt: record.appPath,
                recordedSourcePath: record.iconSourcePath,
                in: paths.iconsDir
            ) else {
                missingSources.append(record.appPath)
                continue
            }

            do {
                if let onHeal = hooks.onHealAppIcon {
                    try await onHeal(record.appPath, source)
                } else {
                    try IconApplier.applyCustomIcon(
                        imagePath: source,
                        toAppAt: record.appPath,
                        paths: paths,
                        options: cfg.icons,
                        refreshCache: false,
                        allowElevation: false
                    )
                }
                repaired.append(record.appPath)
            } catch {
                failed.append(record.appPath)
            }
        }

        if refresh && !repaired.isEmpty {
            AppIconManager.refreshSystemIconCaches(appPaths: repaired)
        }
        await hooks.onReloadConfig?()
        return AnyCodable([
            "checked": AnyCodable(records.count),
            "repaired": AnyCodable(repaired),
            "missingApps": AnyCodable(missingApps),
            "missingSources": AnyCodable(missingSources),
            "failed": AnyCodable(failed)
        ])
    }

    private func handleIconSet(_ params: [String: AnyCodable]) async throws -> AnyCodable {
        guard let rawApp = params["app"]?.stringValue,
              let rawImg = params["image"]?.stringValue else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "Missing 'app' or 'image' parameter")
        }
        let appPath = URL(fileURLWithPath: XDGPaths.expandTilde(rawApp)).standardizedFileURL.path
        let imgPath = URL(fileURLWithPath: XDGPaths.expandTilde(rawImg)).standardizedFileURL.path
        let allowElevation = params["allowElevation"]?.boolValue ?? true
        if allowElevation, let onSetAppIcon = hooks.onSetAppIcon {
            try await onSetAppIcon(appPath, imgPath)
        } else {
            let cfg = AppConfig.load(from: paths.configFile)
            try IconApplier.applyCustomIcon(
                imagePath: imgPath,
                toAppAt: appPath,
                paths: paths,
                options: cfg.icons,
                allowElevation: allowElevation
            )
            await hooks.onReloadConfig?()
        }
        return AnyCodable(["applied": AnyCodable(true), "app": AnyCodable(appPath)])
    }

    private func handleIconRestore(_ params: [String: AnyCodable]) async throws -> AnyCodable {
        guard let rawApp = params["app"]?.stringValue else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "Missing 'app' parameter")
        }
        let appPath = URL(fileURLWithPath: XDGPaths.expandTilde(rawApp)).standardizedFileURL.path
        let allowElevation = params["allowElevation"]?.boolValue ?? true
        if allowElevation, let onRestoreAppIcon = hooks.onRestoreAppIcon {
            try await onRestoreAppIcon(appPath)
        } else {
            let cfg = AppConfig.load(from: paths.configFile)
            try IconApplier.restoreIcon(
                forAppAt: appPath,
                paths: paths,
                options: cfg.icons,
                allowElevation: allowElevation
            )
            await hooks.onReloadConfig?()
        }
        return AnyCodable(["restored": AnyCodable(true), "app": AnyCodable(appPath)])
    }

    private func handleIconExport(_ params: [String: AnyCodable]) throws -> AnyCodable {
        guard let rawDir = params["dir"]?.stringValue, !rawDir.isEmpty else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "Missing 'dir' parameter")
        }
        let destURL = URL(fileURLWithPath: XDGPaths.expandTilde(rawDir), isDirectory: true)
        let ledger = StateLedger.load(from: paths.stateFile)
        let summary = try IconBackupArchive.exportBackup(to: destURL, ledger: ledger, paths: paths)
        return AnyCodable([
            "destination": AnyCodable(summary.destinationPath),
            "exported": AnyCodable(summary.exportedCount),
            "skippedMissingSource": AnyCodable(summary.skippedMissingSource)
        ])
    }

    private func handleIconImport(_ params: [String: AnyCodable]) async throws -> AnyCodable {
        guard let rawDir = params["dir"]?.stringValue, !rawDir.isEmpty else {
            throw RPCError(code: RPCErrorCode.invalidParams, message: "Missing 'dir' parameter")
        }
        let srcURL = URL(fileURLWithPath: XDGPaths.expandTilde(rawDir), isDirectory: true)
        let allowElevation = params["allowElevation"]?.boolValue ?? true
        let summary: IconBackupImportSummary
        if allowElevation, let onImportBackup = hooks.onImportBackup {
            summary = try await onImportBackup(srcURL)
        } else {
            let cfg = AppConfig.load(from: paths.configFile)
            summary = try IconApplier.importBackup(
                from: srcURL,
                paths: paths,
                options: cfg.icons,
                refreshCache: true,
                allowElevation: allowElevation
            )
            await hooks.onReloadConfig?()
        }
        return AnyCodable([
            "applied": AnyCodable(summary.appliedPaths),
            "missingApps": AnyCodable(summary.missingAppPaths),
            "missingAssets": AnyCodable(summary.missingAssetPaths),
            "failed": AnyCodable(summary.failedPaths)
        ])
    }

    private func handleSettingsSet(_ params: [String: AnyCodable]) async throws -> AnyCodable {
        let updated = try AppConfig.mutate(at: paths.configFile) { cfg in
            if let v = params["appearance"]?.stringValue {
                guard ["system", "light", "dark"].contains(v) else {
                    throw RPCError(code: RPCErrorCode.invalidParams, message: "appearance must be system, light, or dark")
                }
                cfg.general.appearance = v
            }
            if let v = params["language"]?.stringValue {
                guard ["system", "en", "zh-Hans"].contains(v) else {
                    throw RPCError(code: RPCErrorCode.invalidParams, message: "language must be system, en, or zh-Hans")
                }
                cfg.general.language = v
            }
            if let v = params["autoHeal"]?.boolValue { cfg.icons.autoHeal = v }
            if let v = params["deepCompatibility"]?.boolValue { cfg.icons.deepCompatibility = v }
        }
        await hooks.onReloadConfig?()
        return AnyCodable([
            "appearance": AnyCodable(updated.general.appearance),
            "language": AnyCodable(updated.general.language),
            "autoHeal": AnyCodable(updated.icons.autoHeal),
            "deepCompatibility": AnyCodable(updated.icons.deepCompatibility)
        ])
    }

    private func handleReset(_ params: [String: AnyCodable]) async -> AnyCodable {
        let removeXdg = params["removeXdg"]?.boolValue ?? false
        let removeCli = params["removeCli"]?.boolValue ?? false
        let summary = await SystemResetter.resetAll(
            paths: paths,
            removeXDGDirs: removeXdg,
            removeCliBinary: removeCli
        )
        await hooks.onReloadConfig?()
        return AnyCodable([
            "restoredAppIcons": AnyCodable(summary.restoredAppIcons),
            "removedLoginItem": AnyCodable(summary.removedLoginItem),
            "removedCliBinary": AnyCodable(summary.removedCliBinary),
            "removedXDGDirs": AnyCodable(summary.removedXDGDirs),
            "failures": AnyCodable(summary.failures)
        ])
    }
}
