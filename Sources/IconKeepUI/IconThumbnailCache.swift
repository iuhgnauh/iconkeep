import AppKit
import Foundation
import IconKeepCore

@MainActor
public final class IconThumbnailCache {
    public static let shared = IconThumbnailCache()
    nonisolated static let listPointDimension: CGFloat = 28
    nonisolated static let listPixelDimension: Int = 64
    nonisolated static let dockPointDimension: CGFloat = 44
    nonisolated static let dockPixelDimension: Int = 96
    nonisolated static let heroPointDimension: CGFloat = 256
    nonisolated static let heroPixelDimension: Int = 512

    private let cache = NSCache<NSString, NSImage>()
    private var inFlightTasks: [String: Task<CGImage?, Never>] = [:]
    private var cacheGeneration = 0

    init(countLimit: Int = 240, totalCostLimit: Int = 36 * 1024 * 1024) {
        cache.countLimit = countLimit
        cache.totalCostLimit = totalCostLimit
    }

    static func cacheKey(appPath: String, refreshRevision: Int, variant: String) -> String {
        "\(appPath)#\(refreshRevision)#\(variant)"
    }

    static func cacheKey(appPath: String, refreshRevision: Int, isHero: Bool = false) -> String {
        cacheKey(appPath: appPath, refreshRevision: refreshRevision, variant: isHero ? "hero" : "list")
    }

    func cachedThumbnail(forAppPath appPath: String, refreshRevision: Int, isHero: Bool = false) -> NSImage? {
        cache.object(forKey: Self.cacheKey(appPath: appPath, refreshRevision: refreshRevision, isHero: isHero) as NSString)
    }

    func cachedDockIcon(forAppPath appPath: String, refreshRevision: Int) -> NSImage? {
        cache.object(forKey: Self.cacheKey(appPath: appPath, refreshRevision: refreshRevision, variant: "dock") as NSString)
    }

    func loadThumbnail(forAppPath appPath: String, refreshRevision: Int, isHero: Bool = false) async -> NSImage? {
        let variant = isHero ? "hero" : "list"
        let pixelDim = isHero ? Self.heroPixelDimension : Self.listPixelDimension
        let pointDim = isHero ? Self.heroPointDimension : Self.listPointDimension
        return await loadRenderedAppIcon(
            appPath: appPath,
            refreshRevision: refreshRevision,
            variant: variant,
            pixelSize: pixelDim,
            pointSize: pointDim
        )
    }

    func loadDockIcon(forAppPath appPath: String, refreshRevision: Int) async -> NSImage? {
        await loadRenderedAppIcon(
            appPath: appPath,
            refreshRevision: refreshRevision,
            variant: "dock",
            pixelSize: Self.dockPixelDimension,
            pointSize: Self.dockPointDimension
        )
    }

    func loadOriginalIcon(forAppPath appPath: String, backupPath: String?) async -> NSImage? {
        let key = "orig#\(appPath)#\(backupPath ?? "")"
        if let cached = cache.object(forKey: key as NSString) {
            return cached
        }

        let generation = cacheGeneration
        let renderTask: Task<CGImage?, Never>
        if let existing = inFlightTasks[key] {
            renderTask = existing
        } else {
            let created = Task.detached(priority: .userInitiated) {
                Self.renderOriginalIconCGImage(forAppPath: appPath, backupPath: backupPath)
            }
            inFlightTasks[key] = created
            renderTask = created
        }

        let cgImage = await renderTask.value
        if inFlightTasks[key] == renderTask {
            inFlightTasks.removeValue(forKey: key)
        }

        guard cacheGeneration == generation, let cgImage else { return nil }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: Self.heroPointDimension, height: Self.heroPointDimension))
        let cost = cgImage.bytesPerRow * cgImage.height
        cache.setObject(image, forKey: key as NSString, cost: max(1, cost))
        return Task.isCancelled ? nil : image
    }

    public func clearAll() {
        cacheGeneration &+= 1
        for task in inFlightTasks.values { task.cancel() }
        inFlightTasks.removeAll()
        cache.removeAllObjects()
    }

    private func loadRenderedAppIcon(
        appPath: String,
        refreshRevision: Int,
        variant: String,
        pixelSize: Int,
        pointSize: CGFloat
    ) async -> NSImage? {
        let key = Self.cacheKey(appPath: appPath, refreshRevision: refreshRevision, variant: variant)
        if let cached = cache.object(forKey: key as NSString) {
            return cached
        }

        let generation = cacheGeneration
        let renderTask: Task<CGImage?, Never>
        if let existing = inFlightTasks[key] {
            renderTask = existing
        } else {
            let created = Task.detached(priority: .userInitiated) {
                Self.renderThumbnailCGImage(forFile: appPath, pixelSize: pixelSize, pointSize: pointSize)
            }
            inFlightTasks[key] = created
            renderTask = created
        }

        let cgImage = await renderTask.value
        if inFlightTasks[key] == renderTask {
            inFlightTasks.removeValue(forKey: key)
        }

        guard cacheGeneration == generation, let cgImage else { return nil }

        let image: NSImage
        if let cached = cache.object(forKey: key as NSString) {
            image = cached
        } else {
            image = NSImage(cgImage: cgImage, size: NSSize(width: pointSize, height: pointSize))
            let cost = cgImage.bytesPerRow * cgImage.height
            cache.setObject(image, forKey: key as NSString, cost: max(1, cost))
        }
        return Task.isCancelled ? nil : image
    }

    nonisolated static func renderOriginalIconCGImage(forAppPath appPath: String, backupPath: String?) -> CGImage? {
        if Task.isCancelled { return nil }
        return autoreleasepool {
            let fm = FileManager.default
            var sourceURL: URL?
            if let backupPath, !backupPath.isEmpty, fm.fileExists(atPath: backupPath) {
                sourceURL = URL(fileURLWithPath: backupPath)
            } else if let relativePath = AppIconManager.resolveBundleIconRelativePath(forAppAt: appPath) {
                let candidate = URL(fileURLWithPath: appPath, isDirectory: true).appendingPathComponent(relativePath)
                if fm.fileExists(atPath: candidate.path) {
                    sourceURL = candidate
                }
            }
            guard let sourceURL, let image = NSImage(contentsOf: sourceURL) else { return nil }
            return renderImageToCGImage(image, pixelSize: heroPixelDimension, pointSize: heroPointDimension)
        }
    }

    nonisolated static func renderThumbnailCGImage(
        forFile appPath: String,
        pixelSize: Int = listPixelDimension,
        pointSize: CGFloat = listPointDimension
    ) -> CGImage? {
        if Task.isCancelled { return nil }
        return autoreleasepool {
            let source = NSWorkspace.shared.icon(forFile: appPath)
            return renderImageToCGImage(source, pixelSize: pixelSize, pointSize: pointSize)
        }
    }

    private nonisolated static func renderImageToCGImage(
        _ source: NSImage,
        pixelSize: Int,
        pointSize: CGFloat
    ) -> CGImage? {
        let scale = CGFloat(pixelSize) / pointSize
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let cgContext = CGContext(
                  data: nil,
                  width: pixelSize,
                  height: pixelSize,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              ) else {
            return nil
        }

        cgContext.interpolationQuality = .high
        cgContext.scaleBy(x: scale, y: scale)

        let nsContext = NSGraphicsContext(cgContext: cgContext, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = nsContext
        nsContext.imageInterpolation = .high

        let srcSize = source.size
        let drawRect: NSRect
        if srcSize.width > 0 && srcSize.height > 0 {
            let ratio = min(pointSize / srcSize.width, pointSize / srcSize.height)
            let drawW = srcSize.width * ratio
            let drawH = srcSize.height * ratio
            drawRect = NSRect(x: (pointSize - drawW) / 2, y: (pointSize - drawH) / 2, width: drawW, height: drawH)
        } else {
            drawRect = NSRect(x: 0, y: 0, width: pointSize, height: pointSize)
        }

        source.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        nsContext.flushGraphics()
        return cgContext.makeImage()
    }
}
