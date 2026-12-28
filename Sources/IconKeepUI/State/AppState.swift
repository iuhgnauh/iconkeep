import AppKit
import Combine
import Foundation
import IconKeepCore

public struct IconHealSummary: Sendable, Equatable {
    public var checkedCount: Int
    public var repairedPaths: [String]
    public var missingAppPaths: [String]
    public var missingSourcePaths: [String]
    public var failedPaths: [String]

    public init(
        checkedCount: Int = 0,
        repairedPaths: [String] = [],
        missingAppPaths: [String] = [],
        missingSourcePaths: [String] = [],
        failedPaths: [String] = []
    ) {
        self.checkedCount = checkedCount
        self.repairedPaths = repairedPaths
        self.missingAppPaths = missingAppPaths
        self.missingSourcePaths = missingSourcePaths
        self.failedPaths = failedPaths
    }
}

@MainActor
public final class AppState: ObservableObject {
    public let paths: XDGPaths

    @Published public var config: AppConfig
    @Published public var ledger: StateLedger
    @Published public var iconStatuses: [AppIconHealthStatus] = []
    @Published public var iconRefreshRevision: Int = 0
    @Published public var cliInstalled: Bool = false
    @Published public var lastError: String?

    public var onMenusNeedRebuild: (() -> Void)?

    private var configWatcher: FileWatcher?
    private var isReloadingFromDisk = false

    public init(
        paths: XDGPaths = .shared,
        enableWatchers: Bool = true
    ) {
        self.paths = paths

        try? paths.ensureDirectoriesExist()
        let loadedConfig = AppConfig.load(from: paths.configFile)
        let loadedLedger = StateLedger.load(from: paths.stateFile)

        self.config = loadedConfig
        self.ledger = loadedLedger

        Localization.setLanguage(loadedConfig.general.language)

        if enableWatchers {
            let cw = FileWatcher(url: paths.configFile, debounceInterval: 0.4) { [weak self] in
                Task { @MainActor in self?.reloadFromDisk() }
            }
            cw.start()
            configWatcher = cw
        }

        refreshAllState()
    }

    public func refreshAllState() {
        refreshIconStatuses()
        cliInstalled = FileManager.default.isExecutableFile(atPath: paths.defaultCliInstallURL.path)
        applyAppearance()
    }

    public func refreshIconStatuses() {
        iconStatuses = AppIconManager.verifyAll(
            ledger: ledger,
            checkUnsignedBundleIcon: config.icons.deepCompatibility
        )
    }

    public func reloadFromDisk() {
        guard !isReloadingFromDisk else { return }
        isReloadingFromDisk = true
        defer { isReloadingFromDisk = false }

        let newConfig = AppConfig.load(from: paths.configFile)
        let newLedger = StateLedger.load(from: paths.stateFile)
        let prevLang = config.general.language

        config = newConfig
        ledger = newLedger

        if prevLang != newConfig.general.language {
            Localization.setLanguage(newConfig.general.language)
            onMenusNeedRebuild?()
        }
        refreshAllState()
    }

    public func mutateConfig(_ transform: (inout AppConfig) -> Void) {
        do {
            config = try AppConfig.mutate(at: paths.configFile, transform)
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func mutateLedger(_ transform: (inout StateLedger) -> Void) {
        if let updated = try? StateLedger.mutate(at: paths.stateFile, transform) {
            ledger = updated
        }
    }

    public func applyAppearance() {
        let resolved: NSAppearance?
        switch config.general.appearance {
        case "light": resolved = NSAppearance(named: .aqua)
        case "dark": resolved = NSAppearance(named: .darkAqua)
        default: resolved = nil
        }
        NSApp.appearance = resolved
        for window in NSApp.windows where window.styleMask.contains(.titled) {
            window.appearance = resolved
            window.contentView?.needsLayout = true
            window.contentView?.needsDisplay = true
        }
    }

    public func setAppearance(_ mode: String) {
        mutateConfig { $0.general.appearance = mode }
        applyAppearance()
    }

    public func setLanguage(_ lang: String) {
        Localization.setLanguage(lang)
        mutateConfig { $0.general.language = lang }
        onMenusNeedRebuild?()
    }

    public func setIconAutoHeal(_ enabled: Bool) {
        guard config.icons.autoHeal != enabled else { return }
        mutateConfig { $0.icons.autoHeal = enabled }
        if enabled {
            Task { @MainActor [weak self] in
                _ = self?.autoHealIconsIfEnabled(refreshCache: true)
            }
        }
    }

    public func setDeepCompatibility(_ enabled: Bool) {
        mutateConfig { $0.icons.deepCompatibility = enabled }
        refreshIconStatuses()
    }

    @discardableResult
    public func healIcons(
        appPaths: [String]? = nil,
        refreshCache: Bool = false,
        allowElevation: Bool = true
    ) -> IconHealSummary {
        let latestLedger = StateLedger.load(from: paths.stateFile)
        let options = config.icons
        let filterSet = appPaths.map(Set.init)
        let records = latestLedger.systemMutations.modifiedAppIcons.filter { record in
            filterSet?.contains(record.appPath) ?? true
        }

        var repairedPaths: [String] = []
        var missingAppPaths: [String] = []
        var missingSourcePaths: [String] = []
        var failedPaths: [String] = []

        for record in records {
            let status = AppIconManager.inspect(
                record: record,
                checkUnsignedBundleIcon: options.deepCompatibility
            )
            guard status.appExists else {
                missingAppPaths.append(record.appPath)
                continue
            }
            if status.isHealthy { continue }

            if status.iconFileExists && status.hasResourceFork && !status.hasFinderCustomFlag && status.bundleIconSynced {
                if AppIconManager.healFinderFlagIfNeeded(appPath: record.appPath),
                   AppIconManager.inspect(record: record, checkUnsignedBundleIcon: options.deepCompatibility).isHealthy {
                    if options.deepCompatibility {
                        AppIconManager.syncGhosttyRuntimeIconConfig(forAppAt: record.appPath, iconSourcePath: record.iconSourcePath)
                    }
                    NSWorkspace.shared.noteFileSystemChanged(record.appPath)
                    repairedPaths.append(record.appPath)
                    continue
                }
            }

            guard let resolvedSource = AppIconManager.resolveIconSourcePath(
                forAppAt: record.appPath,
                recordedSourcePath: record.iconSourcePath,
                in: paths.iconsDir
            ) else {
                missingSourcePaths.append(record.appPath)
                continue
            }

            do {
                try IconApplier.applyCustomIcon(
                    imagePath: resolvedSource,
                    toAppAt: record.appPath,
                    paths: paths,
                    options: options,
                    refreshCache: false,
                    allowElevation: allowElevation,
                    elevationPrompt: L("icons.elevation.prompt")
                )
                repairedPaths.append(record.appPath)
            } catch let applierErr as IconApplierError {
                lastError = applierErr.localizedMessage
                failedPaths.append(record.appPath)
            } catch {
                lastError = error.localizedDescription
                failedPaths.append(record.appPath)
            }
        }

        if refreshCache && !repairedPaths.isEmpty {
            AppIconManager.refreshSystemIconCaches(appPaths: repairedPaths)
        }
        if !repairedPaths.isEmpty {
            iconRefreshRevision &+= 1
        }
        ledger = StateLedger.load(from: paths.stateFile)
        refreshIconStatuses()

        return IconHealSummary(
            checkedCount: records.count,
            repairedPaths: repairedPaths,
            missingAppPaths: missingAppPaths,
            missingSourcePaths: missingSourcePaths,
            failedPaths: failedPaths
        )
    }

    @discardableResult
    internal func autoHealIconsIfEnabled(refreshCache: Bool = true) -> IconHealSummary? {
        guard config.icons.autoHeal, !ledger.systemMutations.modifiedAppIcons.isEmpty else {
            return nil
        }
        return healIcons(appPaths: nil, refreshCache: refreshCache, allowElevation: false)
    }

    public func syncCLIBinaryIfNeeded(force: Bool = false) {
        let fm = FileManager.default
        guard let bundledCLI = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent(AppIdentity.cliName),
              fm.isExecutableFile(atPath: bundledCLI.path) else {
            cliInstalled = fm.isExecutableFile(atPath: paths.defaultCliInstallURL.path)
            return
        }

        let targetURL = paths.defaultCliInstallURL
        let binDir = targetURL.deletingLastPathComponent()

        if !force {
            if !config.general.autoSyncCliOnLaunch {
                cliInstalled = fm.isExecutableFile(atPath: targetURL.path)
                return
            }
            if let srcAttrs = try? fm.attributesOfItem(atPath: bundledCLI.path),
               let dstAttrs = try? fm.attributesOfItem(atPath: targetURL.path),
               let srcSize = srcAttrs[.size] as? Int64,
               let dstSize = dstAttrs[.size] as? Int64,
               srcSize == dstSize,
               (srcAttrs[.modificationDate] as? Date) == (dstAttrs[.modificationDate] as? Date) {
                cliInstalled = true
                return
            }
        }

        do {
            try fm.createDirectory(at: binDir, withIntermediateDirectories: true)
            if fm.fileExists(atPath: targetURL.path) {
                try fm.removeItem(at: targetURL)
            }
            try fm.copyItem(at: bundledCLI, to: targetURL)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: targetURL.path)
            mutateLedger { $0.systemMutations.installedCliPath = targetURL.path }
            cliInstalled = true
        } catch {
            cliInstalled = fm.isExecutableFile(atPath: targetURL.path)
        }
    }
}
