import AppKit
import Foundation

public enum IconApplierError: Error, LocalizedError, Equatable {
    case invalidAppBundle(String)
    case systemProtectedApp(String)
    case permissionDenied(String)
    case invalidImageFile(String)
    case missingExternalIcon(String)
    case failedToApply(String)

    public var errorDescription: String? {
        switch self {
        case .invalidAppBundle(let path):
            return "Not a valid application bundle: \(path)"
        case .systemProtectedApp(let path):
            return "Protected by System Integrity Protection (SIP): \(path)"
        case .permissionDenied(let path):
            return "Permission denied (verify administrator authorization and App Management access in System Settings): \(path)"
        case .invalidImageFile(let path):
            return "Unable to load selected icon image: \(path)"
        case .missingExternalIcon(let path):
            return "No external custom icon found to adopt on: \(path)"
        case .failedToApply(let path):
            return "macOS failed to apply custom icon (check App Management permission in System Settings): \(path)"
        }
    }
}

public enum IconApplier {
    private static let archivableExtensions: Set<String> = ["icns", "png", "jpg", "jpeg", "tiff", "heic"]
    // CarbonCore's Resource Manager inside NSWorkspace.setIcon is not thread-safe.
    private static let workspaceIconLock = NSLock()
    public static let defaultElevationPrompt = "IconKeep needs administrator privileges to modify this application's icon."

    public static func applyCustomIcon(
        imagePath: String,
        toAppAt appPath: String,
        paths: XDGPaths = .shared,
        options: IconsConfig? = nil,
        refreshCache: Bool = true,
        allowElevation: Bool = true,
        elevationPrompt: String = IconApplier.defaultElevationPrompt
    ) throws {
        let effectiveOptions = options ?? AppConfig.load(from: paths.configFile).icons
        let appURL = URL(fileURLWithPath: appPath).standardizedFileURL
        guard FileManager.default.fileExists(atPath: appURL.path),
              appURL.pathExtension == "app" else {
            throw IconApplierError.invalidAppBundle(appPath)
        }
        if AppIconManager.isSIPProtectedApp(appURL.path) {
            throw IconApplierError.systemProtectedApp(appURL.path)
        }

        let imgURL = URL(fileURLWithPath: imagePath).standardizedFileURL
        guard let sourceImage = NSImage(contentsOf: imgURL) else {
            throw IconApplierError.invalidImageFile(imagePath)
        }

        try ensureWriteAccess(forAppAt: appURL.path, allowElevation: allowElevation, prompt: elevationPrompt)

        let shouldSquircle = needsSquircleMask(for: sourceImage, sourceExtension: imgURL.pathExtension)
        let prepared = shouldSquircle
            ? squircleIconImage(from: sourceImage, targetDimension: 512)
            : squareIconImage(from: sourceImage, targetDimension: 512)

        let applied = workspaceIconLock.withLock {
            if NSWorkspace.shared.setIcon(prepared, forFile: appURL.path, options: []) {
                return true
            }
            AppIconManager.removeCustomIconMetadata(forAppAt: appURL.path)
            return NSWorkspace.shared.setIcon(prepared, forFile: appURL.path, options: [])
        }
        guard applied else {
            throw IconApplierError.failedToApply(appURL.path)
        }

        _ = AppIconManager.healFinderFlagIfNeeded(appPath: appURL.path)
        let verified = AppIconManager.inspect(appPath: appURL.path, iconSourcePath: imgURL.path)
        guard verified.isHealthy else {
            throw IconApplierError.failedToApply(appURL.path)
        }

        let archivedPath = try archiveIconIfNeeded(
            sourceURL: imgURL,
            preparedImage: prepared,
            forcePreparedPNG: shouldSquircle,
            forAppAt: appURL.path,
            iconsDir: paths.iconsDir
        )

        let existingRecord = StateLedger.load(from: paths.stateFile).systemMutations.modifiedAppIcons
            .first { $0.appPath == appURL.path }

        let bundleIconSync: BundleIconSyncResult?
        let neutralinoIconSync: BundleIconSyncResult?
        var generatedICNS: Data?
        if effectiveOptions.deepCompatibility {
            let syncSourceImage = shouldSquircle ? prepared : sourceImage
            generatedICNS = makeICNSData(
                fromSourceURL: URL(fileURLWithPath: archivedPath),
                fallbackImage: syncSourceImage
            )
            if let icnsData = generatedICNS {
                bundleIconSync = AppIconManager.syncUnsignedBundleIcon(
                    forAppAt: appURL.path,
                    icnsData: icnsData,
                    existingRecord: existingRecord,
                    iconsDir: paths.iconsDir
                )
            } else {
                bundleIconSync = nil
            }
            if let pngData = renderSquarePNG(from: syncSourceImage, pixelDimension: 1024) {
                neutralinoIconSync = NeutralinoIconPatcher.sync(
                    forAppAt: appURL.path,
                    pngData: pngData,
                    existingRecord: existingRecord,
                    iconsDir: paths.iconsDir
                )
            } else {
                neutralinoIconSync = nil
            }
        } else {
            bundleIconSync = existingRecord.flatMap { rec in
                guard let rel = rec.bundleIconRelativePath,
                      let bak = rec.bundleIconBackupPath,
                      let sha = rec.bundleIconSHA256 else { return nil }
                return BundleIconSyncResult(relativePath: rel, backupPath: bak, sha256: sha)
            }
            neutralinoIconSync = existingRecord.flatMap { rec in
                guard let rel = rec.neutralinoIconEntryPath,
                      let bak = rec.neutralinoIconBackupPath,
                      let sha = rec.neutralinoIconSHA256 else { return nil }
                return BundleIconSyncResult(relativePath: rel, backupPath: bak, sha256: sha)
            }
        }

        try StateLedger.mutate(at: paths.stateFile) { ledger in
            AppIconManager.recordModifiedIcon(
                appPath: appURL.path,
                iconSourcePath: archivedPath,
                bundleIcon: bundleIconSync,
                neutralinoIcon: neutralinoIconSync,
                ledger: &ledger
            )
        }
        if effectiveOptions.deepCompatibility {
            AppIconManager.syncGhosttyRuntimeIconConfig(forAppAt: appURL.path, iconSourcePath: archivedPath)
            if let icnsData = generatedICNS {
                AppIconManager.syncKittyRuntimeIcon(forAppAt: appURL.path, icnsData: icnsData)
            }
        }
        NSWorkspace.shared.noteFileSystemChanged(appURL.path)
        if refreshCache {
            AppIconManager.refreshSystemIconCaches(appPaths: [appURL.path])
        }
    }

    public static func applyCustomIcon(
        image: NSImage,
        toAppAt appPath: String,
        paths: XDGPaths = .shared,
        options: IconsConfig? = nil,
        refreshCache: Bool = true,
        elevationPrompt: String = IconApplier.defaultElevationPrompt
    ) throws {
        let appURL = URL(fileURLWithPath: appPath).standardizedFileURL
        guard FileManager.default.fileExists(atPath: appURL.path),
              appURL.pathExtension == "app" else {
            throw IconApplierError.invalidAppBundle(appPath)
        }
        guard let pngData = encodePNG(image: image) else {
            throw IconApplierError.invalidImageFile("clipboard-image")
        }

        try FileManager.default.createDirectory(at: paths.iconsDir, withIntermediateDirectories: true)
        let baseName = AppIconManager.sanitizedArchiveBaseName(forAppAt: appURL.path)
        let archivedURL = paths.iconsDir.appendingPathComponent("\(baseName).png", isDirectory: false)
        try pngData.write(to: archivedURL, options: .atomic)

        try applyCustomIcon(
            imagePath: archivedURL.path,
            toAppAt: appURL.path,
            paths: paths,
            options: options,
            refreshCache: refreshCache,
            elevationPrompt: elevationPrompt
        )
    }

    public static func adoptExternalIcon(
        forAppAt appPath: String,
        paths: XDGPaths = .shared,
        options: IconsConfig? = nil,
        elevationPrompt: String = IconApplier.defaultElevationPrompt
    ) throws {
        let effectiveOptions = options ?? AppConfig.load(from: paths.configFile).icons
        let appURL = URL(fileURLWithPath: appPath).standardizedFileURL
        guard FileManager.default.fileExists(atPath: appURL.path),
              appURL.pathExtension == "app" else {
            throw IconApplierError.invalidAppBundle(appPath)
        }
        if AppIconManager.isSIPProtectedApp(appURL.path) {
            throw IconApplierError.systemProtectedApp(appURL.path)
        }

        let status = AppIconManager.inspect(appPath: appURL.path)
        guard status.iconFileExists, status.hasResourceFork else {
            throw IconApplierError.missingExternalIcon(appURL.path)
        }

        try ensureWriteAccess(forAppAt: appURL.path, allowElevation: true, prompt: elevationPrompt)

        try FileManager.default.createDirectory(at: paths.iconsDir, withIntermediateDirectories: true)
        let baseName = AppIconManager.sanitizedArchiveBaseName(forAppAt: appURL.path)
        let archivedURL: URL
        if let icnsData = AppIconManager.extractICNSDataFromResourceFork(forAppAt: appURL.path) {
            archivedURL = paths.iconsDir.appendingPathComponent("\(baseName).icns", isDirectory: false)
            try icnsData.write(to: archivedURL, options: .atomic)
        } else {
            let currentIcon = NSWorkspace.shared.icon(forFile: appURL.path)
            guard let pngData = encodePNG(image: squareIconImage(from: currentIcon, targetDimension: 512)) else {
                throw IconApplierError.missingExternalIcon(appURL.path)
            }
            archivedURL = paths.iconsDir.appendingPathComponent("\(baseName).png", isDirectory: false)
            try pngData.write(to: archivedURL, options: .atomic)
        }

        _ = AppIconManager.healFinderFlagIfNeeded(appPath: appURL.path)
        let existingRecord = StateLedger.load(from: paths.stateFile).systemMutations.modifiedAppIcons
            .first { $0.appPath == appURL.path }

        var bundleIconSync: BundleIconSyncResult?
        var neutralinoIconSync: BundleIconSyncResult?
        var generatedICNS: Data?
        if effectiveOptions.deepCompatibility, let archivedImage = NSImage(contentsOf: archivedURL) {
            generatedICNS = makeICNSData(fromSourceURL: archivedURL, fallbackImage: archivedImage)
            if let icnsData = generatedICNS {
                bundleIconSync = AppIconManager.syncUnsignedBundleIcon(
                    forAppAt: appURL.path,
                    icnsData: icnsData,
                    existingRecord: existingRecord,
                    iconsDir: paths.iconsDir
                )
            }
            if let pngData = renderSquarePNG(from: archivedImage, pixelDimension: 1024) {
                neutralinoIconSync = NeutralinoIconPatcher.sync(
                    forAppAt: appURL.path,
                    pngData: pngData,
                    existingRecord: existingRecord,
                    iconsDir: paths.iconsDir
                )
            }
        }

        try StateLedger.mutate(at: paths.stateFile) { ledger in
            AppIconManager.recordModifiedIcon(
                appPath: appURL.path,
                iconSourcePath: archivedURL.path,
                bundleIcon: bundleIconSync,
                neutralinoIcon: neutralinoIconSync,
                ledger: &ledger
            )
        }
        if effectiveOptions.deepCompatibility {
            AppIconManager.syncGhosttyRuntimeIconConfig(forAppAt: appURL.path, iconSourcePath: archivedURL.path)
            if let icnsData = generatedICNS {
                AppIconManager.syncKittyRuntimeIcon(forAppAt: appURL.path, icnsData: icnsData)
            }
        }
        NSWorkspace.shared.noteFileSystemChanged(appURL.path)
    }

    public static func restoreIcon(
        forAppAt appPath: String,
        paths: XDGPaths = .shared,
        options: IconsConfig? = nil,
        refreshCache: Bool = true,
        allowElevation: Bool = true,
        elevationPrompt: String = IconApplier.defaultElevationPrompt
    ) throws {
        let effectiveOptions = options ?? AppConfig.load(from: paths.configFile).icons
        let appURL = URL(fileURLWithPath: appPath).standardizedFileURL
        if AppIconManager.isSIPProtectedApp(appURL.path) {
            throw IconApplierError.systemProtectedApp(appURL.path)
        }

        let currentStatus = AppIconManager.inspect(appPath: appURL.path)
        if currentStatus.appExists && (currentStatus.iconFileExists || currentStatus.hasFinderCustomFlag) {
            try ensureWriteAccess(forAppAt: appURL.path, allowElevation: allowElevation, prompt: elevationPrompt)
        }

        if let record = StateLedger.load(from: paths.stateFile).systemMutations.modifiedAppIcons
            .first(where: { $0.appPath == appURL.path }) {
            AppIconManager.restoreUnsignedBundleIcon(for: record)
        }

        _ = workspaceIconLock.withLock {
            NSWorkspace.shared.setIcon(nil, forFile: appURL.path, options: [])
        }
        AppIconManager.removeCustomIconMetadata(forAppAt: appURL.path)

        let postStatus = AppIconManager.inspect(appPath: appURL.path)
        if postStatus.appExists && postStatus.iconFileExists {
            throw IconApplierError.permissionDenied(appURL.path)
        }

        try StateLedger.mutate(at: paths.stateFile) { ledger in
            AppIconManager.removeModifiedIconRecord(appPath: appURL.path, ledger: &ledger)
        }
        if effectiveOptions.deepCompatibility {
            AppIconManager.syncGhosttyRuntimeIconConfig(forAppAt: appURL.path, iconSourcePath: nil)
            AppIconManager.syncKittyRuntimeIcon(forAppAt: appURL.path, icnsData: nil)
        }
        NSWorkspace.shared.noteFileSystemChanged(appURL.path)
        if refreshCache {
            AppIconManager.refreshSystemIconCaches(appPaths: [appURL.path])
        }
    }

    public static func importBackup(
        from sourceDirectory: URL,
        paths: XDGPaths = .shared,
        options: IconsConfig? = nil,
        refreshCache: Bool = true,
        allowElevation: Bool = true,
        elevationPrompt: String = IconApplier.defaultElevationPrompt
    ) throws -> IconBackupImportSummary {
        let manifest = try IconBackupArchive.loadManifest(from: sourceDirectory)
        var summary = IconBackupImportSummary()
        let fm = FileManager.default

        for entry in manifest.entries {
            let appPath = URL(fileURLWithPath: XDGPaths.expandTilde(entry.appPath)).standardizedFileURL.path
            guard fm.fileExists(atPath: appPath) else {
                summary = IconBackupImportSummary(
                    appliedPaths: summary.appliedPaths,
                    missingAppPaths: summary.missingAppPaths + [appPath],
                    missingAssetPaths: summary.missingAssetPaths,
                    failedPaths: summary.failedPaths
                )
                continue
            }
            guard let assetURL = IconBackupArchive.resolvedAssetURL(for: entry, in: sourceDirectory) else {
                summary = IconBackupImportSummary(
                    appliedPaths: summary.appliedPaths,
                    missingAppPaths: summary.missingAppPaths,
                    missingAssetPaths: summary.missingAssetPaths + [appPath],
                    failedPaths: summary.failedPaths
                )
                continue
            }
            do {
                try applyCustomIcon(
                    imagePath: assetURL.path,
                    toAppAt: appPath,
                    paths: paths,
                    options: options,
                    refreshCache: false,
                    allowElevation: allowElevation,
                    elevationPrompt: elevationPrompt
                )
                summary = IconBackupImportSummary(
                    appliedPaths: summary.appliedPaths + [appPath],
                    missingAppPaths: summary.missingAppPaths,
                    missingAssetPaths: summary.missingAssetPaths,
                    failedPaths: summary.failedPaths
                )
            } catch {
                summary = IconBackupImportSummary(
                    appliedPaths: summary.appliedPaths,
                    missingAppPaths: summary.missingAppPaths,
                    missingAssetPaths: summary.missingAssetPaths,
                    failedPaths: summary.failedPaths + [appPath]
                )
            }
        }

        if refreshCache && !summary.appliedPaths.isEmpty {
            AppIconManager.refreshSystemIconCaches(appPaths: summary.appliedPaths)
        }
        return summary
    }

    /// Automatically returns true only for full-bleed opaque non-.icns images (opaque corners).
    /// Pre-shaped macOS PNG icons with transparent margins/corners and `.icns` files are preserved untouched.
    public static func needsSquircleMask(for image: NSImage, sourceExtension: String) -> Bool {
        if sourceExtension.lowercased() == "icns" {
            return false
        }
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              cg.width >= 4,
              cg.height >= 4 else {
            return false
        }
        switch cg.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast:
            return true
        default:
            break
        }
        let rep = NSBitmapImageRep(cgImage: cg)
        let w = cg.width
        let h = cg.height
        let dx = min(max(1, w / 50), w - 1)
        let dy = min(max(1, h / 50), h - 1)
        let corners = [
            (dx, dy),
            (w - 1 - dx, dy),
            (dx, h - 1 - dy),
            (w - 1 - dx, h - 1 - dy)
        ]
        return corners.allSatisfy { x, y in
            (rep.colorAt(x: x, y: y)?.alphaComponent ?? 1.0) >= 0.85
        }
    }

    /// Renders an image into standard macOS app-icon squircle proportions (824/1024 inset with continuous corners).
    public static func squircleIconImage(from image: NSImage, targetDimension: CGFloat = 512) -> NSImage {
        let size = NSSize(width: targetDimension, height: targetDimension)
        let out = NSImage(size: size)
        out.lockFocus()
        defer { out.unlockFocus() }

        guard let ctx = NSGraphicsContext.current?.cgContext else {
            return squareIconImage(from: image, targetDimension: targetDimension)
        }
        NSGraphicsContext.current?.imageInterpolation = .high

        let inset = targetDimension * (100.0 / 1024.0)
        let tileRect = NSRect(
            x: inset,
            y: inset,
            width: targetDimension - inset * 2,
            height: targetDimension - inset * 2
        )
        let cornerRadius = tileRect.width * 0.2237
        let clipPath = NSBezierPath(roundedRect: tileRect, xRadius: cornerRadius, yRadius: cornerRadius)

        ctx.saveGState()
        clipPath.addClip()
        let srcSize = image.size
        if srcSize.width > 0 && srcSize.height > 0 {
            let ratio = max(tileRect.width / srcSize.width, tileRect.height / srcSize.height)
            let drawW = srcSize.width * ratio
            let drawH = srcSize.height * ratio
            let drawRect = NSRect(
                x: tileRect.midX - drawW / 2,
                y: tileRect.midY - drawH / 2,
                width: drawW,
                height: drawH
            )
            image.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
        ctx.restoreGState()
        return out
    }

    private static func ensureWriteAccess(forAppAt appPath: String, allowElevation: Bool, prompt: String) throws {
        if AppIconManager.isAppBundleWritable(appPath) {
            return
        }
        guard allowElevation, AppIconManager.grantTopLevelWriteAccess(forAppAt: appPath, prompt: prompt) else {
            throw IconApplierError.permissionDenied(appPath)
        }
    }

    private static func archiveIconIfNeeded(
        sourceURL: URL,
        preparedImage: NSImage,
        forcePreparedPNG: Bool,
        forAppAt appPath: String,
        iconsDir: URL
    ) throws -> String {
        let fm = FileManager.default
        try fm.createDirectory(at: iconsDir, withIntermediateDirectories: true)

        let baseName = AppIconManager.sanitizedArchiveBaseName(forAppAt: appPath)
        if forcePreparedPNG, let pngData = encodePNG(image: preparedImage) {
            let dst = iconsDir.appendingPathComponent("\(baseName).png", isDirectory: false)
            try pngData.write(to: dst, options: .atomic)
            return dst.path
        }

        let standardizedIconsDir = iconsDir.standardizedFileURL.path
        if sourceURL.deletingLastPathComponent().standardizedFileURL.path == standardizedIconsDir {
            return sourceURL.path
        }

        let ext = sourceURL.pathExtension.lowercased()
        if archivableExtensions.contains(ext) {
            let dst = iconsDir.appendingPathComponent("\(baseName).\(ext)", isDirectory: false)
            if fm.fileExists(atPath: dst.path) {
                try fm.removeItem(at: dst)
            }
            try fm.copyItem(at: sourceURL, to: dst)
            return dst.path
        }

        guard let pngData = encodePNG(image: preparedImage) else {
            return sourceURL.path
        }
        let dst = iconsDir.appendingPathComponent("\(baseName).png", isDirectory: false)
        try pngData.write(to: dst, options: .atomic)
        return dst.path
    }

    private static func encodePNG(image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        return rep.representation(using: .png, properties: [:])
    }

    private static func makeICNSData(fromSourceURL sourceURL: URL, fallbackImage: NSImage) -> Data? {
        if let raw = try? Data(contentsOf: sourceURL),
           raw.count >= 8,
           raw[0] == 0x69, raw[1] == 0x63, raw[2] == 0x6E, raw[3] == 0x73 {
            return raw
        }

        let specs: [(tag: String, pixels: Int)] = [
            ("ic07", 128),
            ("ic08", 256),
            ("ic09", 512),
            ("ic10", 1024)
        ]

        var body = Data()
        for spec in specs {
            guard let png = renderSquarePNG(from: fallbackImage, pixelDimension: spec.pixels) else {
                continue
            }
            body.append(contentsOf: spec.tag.utf8)
            let chunkLen = UInt32(8 + png.count).bigEndian
            withUnsafeBytes(of: chunkLen) { body.append(contentsOf: $0) }
            body.append(png)
        }
        guard !body.isEmpty else { return nil }

        var icns = Data("icns".utf8)
        let totalLen = UInt32(8 + body.count).bigEndian
        withUnsafeBytes(of: totalLen) { icns.append(contentsOf: $0) }
        icns.append(body)
        return icns
    }

    private static func renderSquarePNG(from image: NSImage, pixelDimension: Int) -> Data? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelDimension,
            pixelsHigh: pixelDimension,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = NSSize(width: pixelDimension, height: pixelDimension)
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
            return nil
        }

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high

        let dim = CGFloat(pixelDimension)
        let srcSize = image.size
        if srcSize.width > 0 && srcSize.height > 0 {
            let ratio = min(dim / srcSize.width, dim / srcSize.height)
            let drawW = srcSize.width * ratio
            let drawH = srcSize.height * ratio
            let rect = NSRect(
                x: (dim - drawW) / 2,
                y: (dim - drawH) / 2,
                width: drawW,
                height: drawH
            )
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
        return rep.representation(using: .png, properties: [:])
    }

    private static func squareIconImage(from image: NSImage, targetDimension: CGFloat) -> NSImage {
        let size = NSSize(width: targetDimension, height: targetDimension)
        let out = NSImage(size: size)
        out.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        let srcSize = image.size
        if srcSize.width > 0 && srcSize.height > 0 {
            let ratio = min(targetDimension / srcSize.width, targetDimension / srcSize.height)
            let drawW = srcSize.width * ratio
            let drawH = srcSize.height * ratio
            let rect = NSRect(
                x: (targetDimension - drawW) / 2,
                y: (targetDimension - drawH) / 2,
                width: drawW,
                height: drawH
            )
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        }
        out.unlockFocus()
        return out
    }
}
