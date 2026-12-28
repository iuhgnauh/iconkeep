import AppKit
import IconKeepCore
import ServiceManagement
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    public static weak var shared: AppDelegate?

    public private(set) var appState: AppState!
    public private(set) var mainMenuController: MainMenuController!

    private var rpcServer: RPCServer?
    private var dispatcher: CommandDispatcher?
    private var mainWindowController: NSWindowController?
    private var settingsWindow: NSWindow?
    private var aboutWindow: NSWindow?

    public override init() {
        super.init()
        AppDelegate.shared = self
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        let state = AppState()
        self.appState = state

        state.syncCLIBinaryIfNeeded()
        cleanupLegacyLoginItemIfNeeded(state: state)

        NSApp.setActivationPolicy(.regular)

        mainMenuController = MainMenuController(delegateHost: self)
        mainMenuController.install()

        state.onMenusNeedRebuild = { [weak self] in
            self?.mainMenuController.install()
            self?.settingsWindow?.title = L("settings.title")
            self?.aboutWindow?.title = L("menu.about")
        }

        setupRPC()
        openMainWindow()

        if state.config.icons.autoHeal && !state.ledger.systemMutations.modifiedAppIcons.isEmpty {
            Task { @MainActor [weak state] in
                _ = state?.autoHealIconsIfEnabled(refreshCache: true)
            }
        }
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openMainWindow()
        }
        return true
    }

    public func applicationWillTerminate(_ notification: Notification) {
        rpcServer?.stop()
    }

    private func cleanupLegacyLoginItemIfNeeded(state: AppState) {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let status = SMAppService.mainApp.status
        guard status == .enabled || status == .requiresApproval || state.ledger.systemMutations.loginItemInstalled else {
            return
        }
        Task {
            if status == .enabled || status == .requiresApproval {
                try? await SMAppService.mainApp.unregister()
            }
            await MainActor.run {
                state.mutateLedger { $0.systemMutations.loginItemInstalled = false }
                state.mutateConfig { $0.general.launchAtLogin = false }
            }
        }
    }

    public func openMainWindow() {
        if let existing = mainWindowController?.window {
            appState.applyAppearance()
            presentWindow(existing)
            return
        }

        let window = buildMainWindow(for: appState)
        mainWindowController = NSWindowController(window: window)
        appState.applyAppearance()
        presentWindow(window)
    }

    func buildMainWindow(for state: AppState) -> NSWindow {
        let minContentSize = NSSize(width: 780, height: 520)
        let maxContentSize = NSSize(width: 1320, height: 880)
        let width = max(Double(minContentSize.width), min(Double(maxContentSize.width), state.ledger.ui.windowWidth ?? 880))
        let height = max(Double(minContentSize.height), min(Double(maxContentSize.height), state.ledger.ui.windowHeight ?? 580))

        let rootView = MainView()
            .environmentObject(state)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = []

        let window = IconKeepWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = L("app.name")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = IKTheme.canvasNSColor
        window.contentViewController = hosting
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.enforcedMinContentSize = minContentSize
        window.contentMaxSize = maxContentSize
        window.maxSize = window.frameRect(forContentRect: NSRect(origin: .zero, size: maxContentSize)).size
        window.setContentSize(NSSize(width: width, height: height))
        window.center()
        return window
    }

    public func openSettingsWindow() {
        if let existing = settingsWindow {
            existing.title = L("settings.title")
            appState.applyAppearance()
            presentWindow(existing)
            return
        }

        let rootView = SettingsView()
            .environmentObject(appState)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = []

        let minContentSize = NSSize(width: 500, height: 440)
        let defaultSize = NSSize(width: 540, height: 508)
        let window = IconKeepWindow(
            contentRect: NSRect(origin: .zero, size: defaultSize),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = L("settings.title")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = IKTheme.canvasNSColor
        window.contentViewController = hosting
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.enforcedMinContentSize = minContentSize
        window.setContentSize(defaultSize)
        window.center()

        settingsWindow = window
        appState.applyAppearance()
        presentWindow(window)
    }

    public func openAboutWindow() {
        if let existing = aboutWindow {
            existing.title = L("menu.about")
            appState.applyAppearance()
            presentWindow(existing)
            return
        }

        let size = NSSize(width: 380, height: 394)
        let hosting = NSHostingController(rootView: AboutWindowView().environmentObject(appState))
        hosting.sizingOptions = []

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = L("menu.about")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.backgroundColor = IKTheme.canvasNSColor
        window.contentViewController = hosting
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
        window.setContentSize(size)
        window.center()
        aboutWindow = window
        appState.applyAppearance()
        presentWindow(window)
    }

    private func presentWindow(_ window: NSWindow) {
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    public func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard !sender.styleMask.contains(.fullScreen) else { return frameSize }
        let minSize = sender.minSize
        let maxSize = sender.maxSize
        return NSSize(
            width: min(maxSize.width, max(minSize.width, frameSize.width)),
            height: min(maxSize.height, max(minSize.height, frameSize.height))
        )
    }

    public func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        if closing === mainWindowController?.window {
            if let closing {
                let contentSize = closing.contentRect(forFrameRect: closing.frame).size
                if contentSize.width >= 780 && contentSize.height >= 520 {
                    appState.mutateLedger { ledger in
                        ledger.ui.windowWidth = Double(contentSize.width)
                        ledger.ui.windowHeight = Double(contentSize.height)
                    }
                }
            }
            closing?.delegate = nil
            mainWindowController = nil
        } else if closing === settingsWindow {
            closing?.delegate = nil
            settingsWindow = nil
        } else if closing === aboutWindow {
            closing?.delegate = nil
            aboutWindow = nil
        }
    }

    private func setupRPC() {
        let state = appState!
        let hooks = CommandHooks(
            onOpenUI: { [weak self] in await MainActor.run { self?.openMainWindow() } },
            onOpenSettings: { [weak self] in await MainActor.run { self?.openSettingsWindow() } },
            onQuit: { await MainActor.run { NSApp.terminate(nil) } },
            onReloadConfig: { [weak state] in await MainActor.run { state?.reloadFromDisk() } },
            onSetAppIcon: { [weak state] appPath, imagePath in
                try await MainActor.run {
                    guard let state else { return }
                    try IconApplier.applyCustomIcon(
                        imagePath: imagePath,
                        toAppAt: appPath,
                        paths: state.paths,
                        options: state.config.icons,
                        elevationPrompt: L("icons.elevation.prompt")
                    )
                    state.ledger = StateLedger.load(from: state.paths.stateFile)
                    state.iconRefreshRevision &+= 1
                    state.refreshAllState()
                }
            },
            onRestoreAppIcon: { [weak state] appPath in
                try await MainActor.run {
                    guard let state else { return }
                    try IconApplier.restoreIcon(
                        forAppAt: appPath,
                        paths: state.paths,
                        options: state.config.icons,
                        elevationPrompt: L("icons.elevation.prompt")
                    )
                    state.ledger = StateLedger.load(from: state.paths.stateFile)
                    state.iconRefreshRevision &+= 1
                    state.refreshAllState()
                }
            },
            onHealAppIcon: { [weak state] appPath, imagePath in
                try await MainActor.run {
                    guard let state else { return }
                    try IconApplier.applyCustomIcon(
                        imagePath: imagePath,
                        toAppAt: appPath,
                        paths: state.paths,
                        options: state.config.icons,
                        refreshCache: false,
                        allowElevation: false
                    )
                    state.ledger = StateLedger.load(from: state.paths.stateFile)
                    state.iconRefreshRevision &+= 1
                    state.refreshAllState()
                }
            },
            onImportBackup: { [weak state] dirURL in
                try await MainActor.run {
                    guard let state else { return IconBackupImportSummary() }
                    let summary = try IconApplier.importBackup(
                        from: dirURL,
                        paths: state.paths,
                        options: state.config.icons,
                        refreshCache: true,
                        elevationPrompt: L("icons.elevation.prompt")
                    )
                    state.ledger = StateLedger.load(from: state.paths.stateFile)
                    state.iconRefreshRevision &+= 1
                    state.refreshAllState()
                    return summary
                }
            }
        )

        let dispatcher = CommandDispatcher(paths: state.paths, hooks: hooks)
        self.dispatcher = dispatcher

        let server = RPCServer(socketURL: state.paths.rpcSocketURL) { request in
            await dispatcher.dispatch(request)
        }
        try? server.start()
        self.rpcServer = server
    }
}
