import AppKit
import Combine
import IconKeepCore
import SwiftUI
import UniformTypeIdentifiers

enum PreviewBackdropMode: String {
    case auto
    case light
    case dark

    var next: PreviewBackdropMode {
        switch self {
        case .auto: return .light
        case .light: return .dark
        case .dark: return .auto
        }
    }

    var systemImage: String {
        switch self {
        case .auto: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    var helpText: String {
        switch self {
        case .auto: return L("icons.backdrop.auto")
        case .light: return L("icons.backdrop.light")
        case .dark: return L("icons.backdrop.dark")
        }
    }
}

@MainActor
private final class StudioStageState: ObservableObject {
    @Published var isDropTargeted = false
    @Published var heroImage: NSImage?
    @Published var originalImage: NSImage?
    @Published var isComparingOriginal = false
    @Published var backdropMode: PreviewBackdropMode = .auto
    var loadedKey: String?
    var loadedAppPath: String?
    var loadedOriginalAppPath: String?
}

struct IconStudioStage: View {
    let item: DiscoveredAppIconItem
    let originalBackupPath: String?
    let leadingDockPaths: [String]
    let trailingDockPaths: [String]
    let isBusy: Bool
    let refreshRevision: Int
    let onChooseImage: () -> Void
    let onApplyImageURL: (URL) -> Void
    let onPasteFromClipboard: () -> Void
    let onAdopt: () -> Void
    let onHeal: () -> Void
    let onRestore: () -> Void

    @StateObject private var stage = StudioStageState()

    private var cacheKey: String {
        IconThumbnailCache.cacheKey(appPath: item.appPath, refreshRevision: refreshRevision, isHero: true)
    }

    private var originalTaskKey: String {
        "\(item.appPath)#\(item.customizationState.rawValue)#\(originalBackupPath ?? "")"
    }

    private var activeImage: NSImage? {
        if stage.isComparingOriginal, let orig = stage.originalImage {
            return orig
        }
        if stage.loadedKey == cacheKey, let img = stage.heroImage { return img }
        if let cached = IconThumbnailCache.shared.cachedThumbnail(forAppPath: item.appPath, refreshRevision: refreshRevision, isHero: true) {
            return cached
        }
        if stage.loadedAppPath == item.appPath { return stage.heroImage }
        return nil
    }

    private var canCompareOriginal: Bool {
        item.customizationState != .defaultIcon && stage.originalImage != nil && stage.loadedOriginalAppPath == item.appPath
    }

    var body: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 4)

            HStack(alignment: .center, spacing: 30) {
                heroDropCanvas
                sizePreviewColumn
            }

            dockComparisonRow

            Spacer(minLength: 4)

            bottomActionBar
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: cacheKey) {
            let key = cacheKey
            if let cached = IconThumbnailCache.shared.cachedThumbnail(forAppPath: item.appPath, refreshRevision: refreshRevision, isHero: true) {
                stage.heroImage = cached
                stage.loadedKey = key
                stage.loadedAppPath = item.appPath
                return
            }
            if let loaded = await IconThumbnailCache.shared.loadThumbnail(forAppPath: item.appPath, refreshRevision: refreshRevision, isHero: true) {
                stage.heroImage = loaded
                stage.loadedKey = key
                stage.loadedAppPath = item.appPath
            }
        }
        .task(id: originalTaskKey) {
            stage.isComparingOriginal = false
            guard item.customizationState != .defaultIcon else {
                stage.originalImage = nil
                stage.loadedOriginalAppPath = item.appPath
                return
            }
            let loaded = await IconThumbnailCache.shared.loadOriginalIcon(
                forAppPath: item.appPath,
                backupPath: originalBackupPath
            )
            stage.originalImage = loaded
            stage.loadedOriginalAppPath = item.appPath
        }
    }

    private var canvasFill: Color {
        if stage.isDropTargeted {
            return IKTheme.cyan.opacity(0.09)
        }
        switch stage.backdropMode {
        case .auto:
            return IKTheme.card
        case .light:
            return Color(red: 0.945, green: 0.950, blue: 0.960)
        case .dark:
            return Color(red: 0.145, green: 0.153, blue: 0.172)
        }
    }

    private var canvasBorder: Color {
        if stage.isDropTargeted {
            return IKTheme.cyan
        }
        switch stage.backdropMode {
        case .auto:
            return IKTheme.cardBorder
        case .light:
            return Color.black.opacity(0.08)
        case .dark:
            return Color.white.opacity(0.08)
        }
    }

    private var heroDropCanvas: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(canvasFill)

            if let image = activeImage {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .padding(14)
                    .opacity(isBusy ? 0.45 : 1.0)
            } else {
                ProgressView()
            }

            if isBusy {
                ProgressView()
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(minWidth: 232, maxWidth: 278, minHeight: 232, maxHeight: 278)
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(canvasBorder, lineWidth: stage.isDropTargeted ? 1.75 : 0.75)
        )
        .shadow(color: IKTheme.cardShadow, radius: 9, y: 3)
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .help(L("icons.dropHint"))
        .onTapGesture {
            if !isBusy { onChooseImage() }
        }
        .onDrop(of: [.fileURL], isTargeted: $stage.isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    private var sizePreviewColumn: some View {
        VStack(spacing: 18) {
            previewIcon(size: 88)
            previewIcon(size: 48)
            previewIcon(size: 26)
            previewIcon(size: 16)
        }
        .frame(width: 96)
        .opacity(isBusy ? 0.45 : 1.0)
    }

    @ViewBuilder
    private func previewIcon(size: CGFloat) -> some View {
        if let image = activeImage {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
        } else {
            RoundedRectangle(cornerRadius: max(3, size * 0.22), style: .continuous)
                .fill(IKTheme.pillTrack)
                .frame(width: size, height: size)
        }
    }

    private var dockComparisonRow: some View {
        HStack(spacing: 10) {
            MiniDockPreviewTray(
                leadingPaths: leadingDockPaths,
                selectedImage: activeImage,
                trailingPaths: trailingDockPaths,
                refreshRevision: refreshRevision,
                backdropMode: stage.backdropMode
            )

            IKIconButton(
                systemImage: stage.backdropMode.systemImage,
                help: stage.backdropMode.helpText
            ) {
                withAnimation(.easeOut(duration: 0.16)) {
                    stage.backdropMode = stage.backdropMode.next
                }
            }
        }
    }

    private var bottomActionBar: some View {
        HStack(spacing: 8) {
            IKButton(L("icons.chooseShort"), systemImage: "photo", disabled: isBusy, action: onChooseImage)

            IKButton(L("icons.pasteShort"), systemImage: "doc.on.clipboard", disabled: isBusy, action: onPasteFromClipboard)
                .keyboardShortcut("v", modifiers: [.command, .shift])

            if item.customizationState == .externalCustom {
                IKButton(L("icons.adoptShort"), systemImage: "checkmark.seal", tint: IKTheme.cyan, disabled: isBusy, action: onAdopt)
            } else if item.customizationState == .managedBroken {
                IKButton(L("icons.repairShort"), systemImage: "wrench.and.screwdriver", tint: IKTheme.amber, disabled: isBusy, action: onHeal)
            }

            IKButton(
                L("icons.restoreDefaultShort"),
                systemImage: "arrow.uturn.backward",
                disabled: isBusy || item.customizationState == .defaultIcon,
                action: onRestore
            )

            Spacer(minLength: 8)

            if canCompareOriginal {
                compareOriginalButton
            }
        }
    }

    private var compareOriginalButton: some View {
        HStack(spacing: 5) {
            Image(systemName: "eye")
                .font(.system(size: 11, weight: .semibold))
            Text(L("icons.compareOriginal"))
                .font(.system(size: 11.5, weight: .medium))
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(stage.isComparingOriginal ? IKTheme.cyan : .secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5.5)
        .background(
            stage.isComparingOriginal ? IKTheme.cyan.opacity(0.14) : IKTheme.softButtonFill,
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(stage.isComparingOriginal ? IKTheme.cyan.opacity(0.28) : IKTheme.softButtonBorder, lineWidth: 0.75)
        )
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !stage.isComparingOriginal {
                        stage.isComparingOriginal = true
                    }
                }
                .onEnded { _ in
                    stage.isComparingOriginal = false
                }
        )
        .help(L("icons.compareOriginal.help"))
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let resolvedURL: URL?
            if let data = item as? Data {
                resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
            } else if let url = item as? URL {
                resolvedURL = url
            } else if let str = item as? String {
                resolvedURL = URL(string: str)
            } else {
                resolvedURL = nil
            }
            Task { @MainActor in
                guard let url = resolvedURL, url.isFileURL, NSImage(contentsOf: url) != nil else {
                    QuickToastHUD.show(L("icons.invalidDropToast"))
                    return
                }
                onApplyImageURL(url)
            }
        }
        return true
    }
}

private struct MiniDockPreviewTray: View {
    let leadingPaths: [String]
    let selectedImage: NSImage?
    let trailingPaths: [String]
    let refreshRevision: Int
    let backdropMode: PreviewBackdropMode

    private var trayFill: Color {
        switch backdropMode {
        case .auto:
            return IKTheme.card
        case .light:
            return Color(red: 0.945, green: 0.952, blue: 0.965)
        case .dark:
            return Color(red: 0.145, green: 0.153, blue: 0.172)
        }
    }

    private var trayBorder: Color {
        switch backdropMode {
        case .auto:
            return IKTheme.cardBorder
        case .light:
            return Color.black.opacity(0.09)
        case .dark:
            return Color.white.opacity(0.11)
        }
    }

    private var indicatorDotColor: Color {
        switch backdropMode {
        case .auto:
            return Color.primary.opacity(0.6)
        case .light:
            return Color.black.opacity(0.55)
        case .dark:
            return Color.white.opacity(0.72)
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(leadingPaths, id: \.self) { path in
                DockNeighborIcon(appPath: path, refreshRevision: refreshRevision)
            }

            VStack(spacing: 3) {
                Group {
                    if let selectedImage {
                        Image(nsImage: selectedImage)
                            .resizable()
                            .interpolation(.high)
                    } else {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(IKTheme.pillTrack)
                    }
                }
                .frame(width: 42, height: 42)

                Circle()
                    .fill(indicatorDotColor)
                    .frame(width: 4, height: 4)
            }

            ForEach(trailingPaths, id: \.self) { path in
                DockNeighborIcon(appPath: path, refreshRevision: refreshRevision)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 9)
        .padding(.bottom, 5)
        .background(trayFill, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(trayBorder, lineWidth: 0.75)
        )
        .shadow(color: IKTheme.cardShadow, radius: 7, y: 2)
        .help(L("icons.dockPreview.help"))
    }
}

@MainActor
private final class DockIconImageState: ObservableObject {
    @Published var image: NSImage?
    var loadedKey: String?
}

private struct DockNeighborIcon: View {
    let appPath: String
    let refreshRevision: Int
    @StateObject private var state = DockIconImageState()

    private var cacheKey: String {
        IconThumbnailCache.cacheKey(appPath: appPath, refreshRevision: refreshRevision, variant: "dock")
    }

    private var displayed: NSImage? {
        if state.loadedKey == cacheKey, let img = state.image { return img }
        return IconThumbnailCache.shared.cachedDockIcon(forAppPath: appPath, refreshRevision: refreshRevision) ?? state.image
    }

    var body: some View {
        Group {
            if let displayed {
                Image(nsImage: displayed)
                    .resizable()
                    .interpolation(.high)
            } else {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(IKTheme.pillTrack)
            }
        }
        .frame(width: 42, height: 42)
        .task(id: cacheKey) {
            let key = cacheKey
            if let cached = IconThumbnailCache.shared.cachedDockIcon(forAppPath: appPath, refreshRevision: refreshRevision) {
                state.image = cached
                state.loadedKey = key
                return
            }
            if let loaded = await IconThumbnailCache.shared.loadDockIcon(forAppPath: appPath, refreshRevision: refreshRevision) {
                state.image = loaded
                state.loadedKey = key
            }
        }
    }
}
