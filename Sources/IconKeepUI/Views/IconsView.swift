import AppKit
import Combine
import IconKeepCore
import SwiftUI

@MainActor
private final class IconsViewModel: ObservableObject {
    @Published var searchText = ""
    @Published var apps: [DiscoveredAppIconItem] = []
    @Published var selectedAppPath: String?
    @Published var busyAppPaths: Set<String> = []
    @Published var isLoading = false

    private var scanGeneration = 0

    var filteredApps: [DiscoveredAppIconItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return apps }
        return apps.filter { item in
            item.displayName.localizedCaseInsensitiveContains(query)
                || item.appPath.localizedCaseInsensitiveContains(query)
                || (item.bundleIdentifier?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    var selectedApp: DiscoveredAppIconItem? {
        if let selectedAppPath, let match = filteredApps.first(where: { $0.appPath == selectedAppPath }) {
            return match
        }
        return filteredApps.first
    }

    func fixedDockReferencePaths() -> (leading: [String], trailing: [String]) {
        let fm = FileManager.default
        let leading = [
            "/System/Library/CoreServices/Finder.app",
            "/System/Applications/App Store.app"
        ].filter { fm.fileExists(atPath: $0) }
        let trailing = [
            "/System/Applications/Mail.app",
            "/System/Applications/System Settings.app"
        ].filter { fm.fileExists(atPath: $0) }
        return (leading, trailing)
    }

    func refreshApps(ledger: StateLedger, checkUnsignedBundleIcon: Bool) {
        scanGeneration &+= 1
        let gen = scanGeneration
        if apps.isEmpty { isLoading = true }
        Task { @MainActor [weak self] in
            let discovered = await Task.detached(priority: .userInitiated) {
                AppIconManager.discoverInstalledApplications(
                    ledger: ledger,
                    checkUnsignedBundleIcon: checkUnsignedBundleIcon
                )
            }.value
            guard let self, self.scanGeneration == gen else { return }
            self.apps = discovered
            if let current = self.selectedAppPath,
               discovered.contains(where: { $0.appPath == current }) {
                // Preserve active selection across reloads.
            } else {
                self.selectedAppPath = discovered.first?.appPath
            }
            self.isLoading = false
        }
    }
}

public struct IconsView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var vm = IconsViewModel()

    public init() {}

    public var body: some View {
        HStack(spacing: 0) {
            sidebarContent
                .frame(width: 236)
                .background(IKSidebarBackdrop())

            Rectangle()
                .fill(IKTheme.hairline)
                .frame(width: 1)

            VStack(spacing: 0) {
                topBar
                detailStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(IKTheme.canvas)
        }
        .ignoresSafeArea(.container, edges: .top)
        .id(appState.config.general.language)
        .onAppear {
            vm.refreshApps(ledger: appState.ledger, checkUnsignedBundleIcon: appState.config.icons.deepCompatibility)
        }
        .onChange(of: appState.iconStatuses) {
            vm.refreshApps(ledger: appState.ledger, checkUnsignedBundleIcon: appState.config.icons.deepCompatibility)
        }
        .onChange(of: appState.iconRefreshRevision) {
            IconThumbnailCache.shared.clearAll()
            vm.refreshApps(ledger: appState.ledger, checkUnsignedBundleIcon: appState.config.icons.deepCompatibility)
        }
    }

    private var sidebarContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField(L("icons.search.placeholder"), text: $vm.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !vm.searchText.isEmpty {
                    Button { vm.searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(IKTheme.softButtonFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(IKTheme.softButtonBorder, lineWidth: 0.75)
            )
            .padding(.horizontal, 10)
            .padding(.top, 46)
            .padding(.bottom, 10)

            Rectangle()
                .fill(IKTheme.hairline)
                .frame(height: 1)
                .padding(.horizontal, 10)

            if vm.isLoading && vm.apps.isEmpty {
                VStack {
                    Spacer()
                    ProgressView().controlSize(.small)
                    Spacer()
                }
            } else if vm.filteredApps.isEmpty {
                VStack(spacing: 6) {
                    Spacer()
                    Text(vm.searchText.isEmpty ? L("icons.empty") : L("icons.noSearchMatch"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                    Spacer()
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(vm.filteredApps) { item in
                            let selected = vm.selectedApp?.appPath == item.appPath
                            AppSidebarRow(
                                item: item,
                                isSelected: selected,
                                refreshRevision: appState.iconRefreshRevision,
                                onSelect: { vm.selectedAppPath = item.appPath }
                            )
                            .contextMenu {
                                appContextMenu(for: item)
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var hasAnyBrokenIcon: Bool {
        appState.iconStatuses.contains { $0.appExists && !$0.isHealthy }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            if let selected = vm.selectedApp {
                HStack(spacing: 8) {
                    Text(selected.displayName)
                        .font(.system(size: 19, weight: .bold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .textSelection(.enabled)

                    statusBadge(for: selected)

                    if !selected.isWritable {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .help(L("icons.needsAuth.help"))
                    }
                }
            } else {
                Text(L("app.name"))
                    .font(.system(size: 19, weight: .bold))
            }

            Spacer(minLength: 10)

            if hasAnyBrokenIcon {
                IKButton(L("icons.repairAllShort"), systemImage: "wrench.and.screwdriver", tint: IKTheme.amber) {
                    let summary = appState.healIcons(refreshCache: true)
                    showHealToast(summary)
                }
            }

            IKIconMenuButton(
                systemImage: "ellipsis",
                help: L("icons.moreActions"),
                entries: overflowMenuEntries
            )

            IKIconButton(systemImage: "gearshape", help: L("icons.settings")) {
                AppDelegate.shared?.openSettingsWindow()
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    private var overflowMenuEntries: [IKMenuEntry] {
        var entries: [IKMenuEntry] = []
        if let selected = vm.selectedApp {
            entries.append(IKMenuEntry(title: L("icons.pasteClipboard"), systemImage: "doc.on.clipboard") {
                pasteClipboardIcon(for: selected)
            })
            entries.append(IKMenuEntry(title: L("common.openFinder"), systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: selected.appPath)])
            })
            entries.append(.separator)
        }
        entries.append(IKMenuEntry(title: L("icons.verifyHeal"), systemImage: "checkmark.shield") {
            let summary = appState.healIcons(refreshCache: true)
            showHealToast(summary)
        })
        entries.append(IKMenuEntry(title: L("icons.refreshCache"), systemImage: "arrow.clockwise") {
            refreshIconCache()
        })
        entries.append(.separator)
        entries.append(IKMenuEntry(title: L("icons.exportBackup"), systemImage: "square.and.arrow.up") {
            exportBackupFolder()
        })
        entries.append(IKMenuEntry(title: L("icons.importBackup"), systemImage: "square.and.arrow.down") {
            importBackupFolder()
        })
        return entries
    }

    @ViewBuilder
    private func statusBadge(for item: DiscoveredAppIconItem) -> some View {
        switch item.customizationState {
        case .managedHealthy:
            IKBadgePill(label: L("icons.status.managed"), color: IKTheme.green)
        case .managedBroken:
            IKBadgePill(label: L("icons.broken"), color: IKTheme.amber)
        case .externalCustom:
            IKBadgePill(label: L("icons.status.external"), color: IKTheme.cyan)
        case .defaultIcon:
            EmptyView()
        }
    }

    @ViewBuilder
    private var detailStage: some View {
        if let selected = vm.selectedApp {
            let neighbors = vm.fixedDockReferencePaths()
            let backupPath = appState.ledger.systemMutations.modifiedAppIcons
                .first(where: { URL(fileURLWithPath: $0.appPath).standardizedFileURL.path == selected.appPath })?
                .bundleIconBackupPath

            IconStudioStage(
                item: selected,
                originalBackupPath: backupPath,
                leadingDockPaths: neighbors.leading,
                trailingDockPaths: neighbors.trailing,
                isBusy: vm.busyAppPaths.contains(selected.appPath),
                refreshRevision: appState.iconRefreshRevision,
                onChooseImage: { pickAndApplyImage(for: selected) },
                onApplyImageURL: { url in applyImageURL(url, to: selected) },
                onPasteFromClipboard: { pasteClipboardIcon(for: selected) },
                onAdopt: { adoptExternalIcon(for: selected) },
                onHeal: { healSingleApp(selected) },
                onRestore: { restoreIcon(for: selected) }
            )
            .contextMenu {
                appContextMenu(for: selected)
            }
        } else {
            VStack(spacing: 10) {
                Image(systemName: "app.dashed")
                    .font(.system(size: 36))
                    .foregroundStyle(.tertiary)
                Text(L("icons.selectAppPrompt"))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func appContextMenu(for item: DiscoveredAppIconItem) -> some View {
        Button(L("icons.chooseShort")) { pickAndApplyImage(for: item) }
        Button(L("icons.pasteClipboard")) { pasteClipboardIcon(for: item) }
        if item.customizationState == .externalCustom {
            Button(L("icons.adoptShort")) { adoptExternalIcon(for: item) }
        }
        if item.customizationState == .managedBroken {
            Button(L("icons.repairShort")) { healSingleApp(item) }
        }
        if item.customizationState != .defaultIcon {
            Button(L("icons.restoreDefaultShort")) { restoreIcon(for: item) }
        }
        Divider()
        Button(L("common.openFinder")) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.appPath)])
        }
    }

    private func refreshIconCache() {
        let paths = appState.iconStatuses.map(\.appPath)
        for p in paths { NSWorkspace.shared.noteFileSystemChanged(p) }
        AppIconManager.refreshSystemIconCaches(appPaths: paths)
        IconThumbnailCache.shared.clearAll()
        appState.iconRefreshRevision &+= 1
        appState.refreshIconStatuses()
        vm.refreshApps(ledger: appState.ledger, checkUnsignedBundleIcon: appState.config.icons.deepCompatibility)
        QuickToastHUD.show(L("icons.cacheRefreshedToast"))
    }

    private func pickAndApplyImage(for item: DiscoveredAppIconItem) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.icns, .png, .jpeg, .tiff, .heic]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            applyImageURL(url, to: item)
        }
    }

    private func applyImageURL(_ url: URL, to item: DiscoveredAppIconItem) {
        let options = appState.config.icons
        let prompt = L("icons.elevation.prompt")
        runCardOperation(for: item.appPath) { paths in
            try IconApplier.applyCustomIcon(
                imagePath: url.path,
                toAppAt: item.appPath,
                paths: paths,
                options: options,
                elevationPrompt: prompt
            )
        } onSuccess: {
            QuickToastHUD.show(String(format: L("icons.appliedToast"), item.displayName))
        }
    }

    private func pasteClipboardIcon(for item: DiscoveredAppIconItem) {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let firstURL = urls.first(where: { NSImage(contentsOf: $0) != nil }) {
            applyImageURL(firstURL, to: item)
            return
        }
        if let image = NSImage(pasteboard: pb),
           let imageData = image.tiffRepresentation {
            let options = appState.config.icons
            let prompt = L("icons.elevation.prompt")
            runCardOperation(for: item.appPath) { paths in
                guard let decoded = NSImage(data: imageData) else {
                    throw IconApplierError.invalidImageFile("clipboard-image")
                }
                try IconApplier.applyCustomIcon(
                    image: decoded,
                    toAppAt: item.appPath,
                    paths: paths,
                    options: options,
                    elevationPrompt: prompt
                )
            } onSuccess: {
                QuickToastHUD.show(String(format: L("icons.appliedToast"), item.displayName))
            }
            return
        }
        QuickToastHUD.show(L("icons.clipboardEmptyToast"))
    }

    private func adoptExternalIcon(for item: DiscoveredAppIconItem) {
        let options = appState.config.icons
        let prompt = L("icons.elevation.prompt")
        runCardOperation(for: item.appPath) { paths in
            try IconApplier.adoptExternalIcon(
                forAppAt: item.appPath,
                paths: paths,
                options: options,
                elevationPrompt: prompt
            )
        } onSuccess: {
            QuickToastHUD.show(String(format: L("icons.adoptedToast"), item.displayName))
        }
    }

    private func healSingleApp(_ item: DiscoveredAppIconItem) {
        let summary = appState.healIcons(appPaths: [item.appPath], refreshCache: true)
        vm.refreshApps(ledger: appState.ledger, checkUnsignedBundleIcon: appState.config.icons.deepCompatibility)
        showHealToast(summary)
    }

    private func restoreIcon(for item: DiscoveredAppIconItem) {
        let options = appState.config.icons
        let prompt = L("icons.elevation.prompt")
        runCardOperation(for: item.appPath) { paths in
            try IconApplier.restoreIcon(
                forAppAt: item.appPath,
                paths: paths,
                options: options,
                elevationPrompt: prompt
            )
        } onSuccess: {
            QuickToastHUD.show(String(format: L("icons.restoredToast"), item.displayName))
        }
    }

    private func exportBackupFolder() {
        guard !appState.ledger.systemMutations.modifiedAppIcons.isEmpty else {
            QuickToastHUD.show(L("icons.exportEmptyToast"))
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        let target = dir.appendingPathComponent("IconKeep-Backup", isDirectory: true)
        do {
            let summary = try IconBackupArchive.exportBackup(to: target, ledger: appState.ledger, paths: appState.paths)
            QuickToastHUD.show(String(format: L("icons.exportSuccessToast"), summary.exportedCount))
        } catch {
            QuickToastHUD.show(error.localizedDescription)
        }
    }

    private func importBackupFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        let paths = appState.paths
        let options = appState.config.icons
        let prompt = L("icons.elevation.prompt")
        Task.detached(priority: .userInitiated) {
            let result = Result {
                try IconApplier.importBackup(
                    from: dir,
                    paths: paths,
                    options: options,
                    refreshCache: true,
                    elevationPrompt: prompt
                )
            }
            await MainActor.run {
                switch result {
                case .success(let summary):
                    appState.ledger = StateLedger.load(from: paths.stateFile)
                    appState.iconRefreshRevision &+= 1
                    appState.refreshAllState()
                    vm.refreshApps(ledger: appState.ledger, checkUnsignedBundleIcon: options.deepCompatibility)
                    QuickToastHUD.show(String(
                        format: L("icons.importSummaryToast"),
                        summary.appliedPaths.count,
                        summary.missingAppPaths.count,
                        summary.failedPaths.count
                    ))
                case .failure(let error):
                    let message = (error as? IconApplierError)?.localizedMessage ?? error.localizedDescription
                    QuickToastHUD.show(message)
                }
            }
        }
    }

    private func runCardOperation(
        for appPath: String,
        operation: @Sendable @escaping (XDGPaths) throws -> Void,
        onSuccess: @MainActor @escaping () -> Void
    ) {
        guard !vm.busyAppPaths.contains(appPath) else { return }
        vm.busyAppPaths.insert(appPath)
        let paths = appState.paths

        Task.detached(priority: .userInitiated) {
            let result: Result<Void, Error>
            do {
                try operation(paths)
                result = .success(())
            } catch {
                result = .failure(error)
            }

            await MainActor.run {
                vm.busyAppPaths.remove(appPath)
                switch result {
                case .success:
                    appState.ledger = StateLedger.load(from: paths.stateFile)
                    appState.iconRefreshRevision &+= 1
                    appState.refreshAllState()
                    vm.refreshApps(ledger: appState.ledger, checkUnsignedBundleIcon: appState.config.icons.deepCompatibility)
                    onSuccess()
                case .failure(let error):
                    let message = (error as? IconApplierError)?.localizedMessage ?? error.localizedDescription
                    QuickToastHUD.show(message)
                }
            }
        }
    }

    private func showHealToast(_ summary: IconHealSummary) {
        let outcomes = [
            ("icons.repairedToast", summary.repairedPaths.count),
            ("icons.missingAppsToast", summary.missingAppPaths.count),
            ("icons.missingSourceToast", summary.missingSourcePaths.count),
            ("icons.repairFailedToast", summary.failedPaths.count)
        ]
        let messages = outcomes.compactMap { key, count in
            count > 0 ? String(format: L(key), count) : nil
        }
        QuickToastHUD.show(messages.isEmpty ? L("icons.allHealthyToast") : messages.joined(separator: " · "))
    }
}

@MainActor
private final class SidebarRowImageState: ObservableObject {
    @Published var thumbnail: NSImage?
    @Published var isHovered = false
    var loadedKey: String?
}

private struct AppSidebarRow: View {
    let item: DiscoveredAppIconItem
    let isSelected: Bool
    let refreshRevision: Int
    let onSelect: () -> Void
    @StateObject private var state = SidebarRowImageState()

    private var cacheKey: String {
        IconThumbnailCache.cacheKey(appPath: item.appPath, refreshRevision: refreshRevision, isHero: false)
    }

    private var displayedThumbnail: NSImage? {
        if state.loadedKey == cacheKey, let img = state.thumbnail { return img }
        return IconThumbnailCache.shared.cachedThumbnail(forAppPath: item.appPath, refreshRevision: refreshRevision, isHero: false)
            ?? state.thumbnail
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 9) {
                Group {
                    if let img = displayedThumbnail {
                        Image(nsImage: img).resizable().interpolation(.high)
                    } else {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(IKTheme.pillTrack)
                    }
                }
                .frame(width: 24, height: 24)

                Text(item.displayName)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.86))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                if let dotColor = statusDotColor {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 6.5, height: 6.5)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(rowFill)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { state.isHovered = $0 }
        .task(id: cacheKey) {
            let key = cacheKey
            if let cached = IconThumbnailCache.shared.cachedThumbnail(forAppPath: item.appPath, refreshRevision: refreshRevision, isHero: false) {
                state.thumbnail = cached
                state.loadedKey = key
                return
            }
            if let loaded = await IconThumbnailCache.shared.loadThumbnail(forAppPath: item.appPath, refreshRevision: refreshRevision, isHero: false) {
                state.thumbnail = loaded
                state.loadedKey = key
            }
        }
    }

    private var rowFill: Color {
        if isSelected { return IKTheme.sidebarSelection }
        if state.isHovered { return IKTheme.rowHover }
        return Color.clear
    }

    private var statusDotColor: Color? {
        switch item.customizationState {
        case .managedHealthy: return IKTheme.green
        case .managedBroken: return IKTheme.amber
        case .externalCustom: return IKTheme.cyan
        case .defaultIcon: return nil
        }
    }
}
