import AppKit
import Foundation
import IconKeepCore
@testable import IconKeepUI
import Testing

@Suite("IconKeepIntegrationTests", .serialized)
struct IconKeepIntegrationTests {
    private func makeSandbox() throws -> (base: URL, paths: XDGPaths) {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("iconkeep-int-\(UUID().uuidString)", isDirectory: true)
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

    private func makePNG(color: NSColor, size: Int = 64) throws -> Data {
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: size,
            pixelsHigh: size,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSRect(x: 0, y: 0, width: size, height: size).fill()
        NSGraphicsContext.restoreGraphicsState()
        return try #require(rep.representation(using: .png, properties: [:]))
    }

    private func makeICNS(fromPNG png: Data) -> Data {
        var chunk = Data("ic07".utf8)
        let chunkLen = UInt32(8 + png.count).bigEndian
        withUnsafeBytes(of: chunkLen) { chunk.append(contentsOf: $0) }
        chunk.append(png)
        var file = Data("icns".utf8)
        let totalLen = UInt32(8 + chunk.count).bigEndian
        withUnsafeBytes(of: totalLen) { file.append(contentsOf: $0) }
        file.append(chunk)
        return file
    }

    private func makeAppBundle(
        at appURL: URL,
        iconFileName: String = "icon.icns",
        iconData: Data,
        adHocSign: Bool = false
    ) throws -> URL {
        let fm = FileManager.default
        let macOSDir = appURL.appendingPathComponent("Contents/MacOS", isDirectory: true)
        let resDir = appURL.appendingPathComponent("Contents/Resources", isDirectory: true)
        try fm.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: resDir, withIntermediateDirectories: true)

        let infoPlist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>CFBundleExecutable</key><string>launch</string>
            <key>CFBundleIconFile</key><string>\(iconFileName)</string>
            <key>CFBundleIdentifier</key><string>com.example.\(appURL.deletingPathExtension().lastPathComponent.lowercased())</string>
            <key>CFBundleName</key><string>\(appURL.deletingPathExtension().lastPathComponent)</string>
            <key>CFBundlePackageType</key><string>APPL</string>
            <key>CFBundleVersion</key><string>1.0</string>
        </dict>
        </plist>
        """
        try infoPlist.write(to: appURL.appendingPathComponent("Contents/Info.plist"), atomically: true, encoding: .utf8)
        let execURL = macOSDir.appendingPathComponent("launch")
        try "#!/bin/sh\nexit 0\n".write(to: execURL, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execURL.path)

        let actualName = iconFileName.lowercased().hasSuffix(".icns") ? iconFileName : "\(iconFileName).icns"
        let bundleIconURL = resDir.appendingPathComponent(actualName)
        try iconData.write(to: bundleIconURL)

        if adHocSign {
            let sign = ProcessTable.runSync(
                executable: "/usr/bin/codesign",
                arguments: ["--force", "--sign", "-", appURL.path],
                captureOutput: true,
                mergeStderr: true
            )
            #expect(sign.exitStatus == 0)
        }
        return bundleIconURL
    }

    private func makeASAR(entries: [String: Data]) throws -> Data {
        var payload = Data()
        var rootFiles: [String: Any] = [:]
        func insert(_ components: ArraySlice<String>, into dict: inout [String: Any], data: Data) {
            guard let head = components.first else { return }
            if components.count == 1 {
                let offset = payload.count
                payload.append(data)
                dict[head] = ["offset": String(offset), "size": data.count]
            } else {
                var sub = (dict[head] as? [String: Any])?["files"] as? [String: Any] ?? [:]
                insert(components.dropFirst(), into: &sub, data: data)
                dict[head] = ["files": sub]
            }
        }
        for key in entries.keys.sorted() {
            insert(key.split(separator: "/").map(String.init)[...], into: &rootFiles, data: entries[key]!)
        }
        let jsonBytes = try JSONSerialization.data(withJSONObject: ["files": rootFiles], options: [.sortedKeys])
        let pad = (4 - (jsonBytes.count % 4)) % 4
        let u2 = UInt32(4 + jsonBytes.count + pad)
        let u1 = UInt32(4) + u2
        var out = Data()
        for val in [UInt32(4), u1, u2, UInt32(jsonBytes.count)] {
            var le = val.littleEndian
            withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
        }
        out.append(jsonBytes)
        if pad > 0 { out.append(Data(repeating: 0, count: pad)) }
        out.append(payload)
        return out
    }

    @Test func unsignedBundleSyncIsOptInAndHealsWhenEnabled() async throws {
        let (base, paths) = try makeSandbox()
        defer { try? FileManager.default.removeItem(at: base) }

        let originalICNS = makeICNS(fromPNG: try makePNG(color: .systemGray, size: 128))
        let customICNS = makeICNS(fromPNG: try makePNG(color: .systemOrange, size: 128))
        let appURL = base.appendingPathComponent("UnsignedApp.app", isDirectory: true)
        let bundleIconURL = try makeAppBundle(at: appURL, iconData: originalICNS)
        let iconFile = base.appendingPathComponent("custom.icns")
        try customICNS.write(to: iconFile)

        // Default (deepCompatibility == false) leaves bundle icon untouched.
        try IconApplier.applyCustomIcon(
            imagePath: iconFile.path,
            toAppAt: appURL.path,
            paths: paths,
            options: IconsConfig(deepCompatibility: false),
            refreshCache: false
        )
        #expect(try Data(contentsOf: bundleIconURL) == originalICNS)

        // Enabling deepCompatibility updates bundle icon, heals overwrite, and restores original.
        let optIn = IconsConfig(deepCompatibility: true)
        try AppConfig(icons: optIn).save(to: paths.configFile)
        try IconApplier.applyCustomIcon(
            imagePath: iconFile.path,
            toAppAt: appURL.path,
            paths: paths,
            options: optIn,
            refreshCache: false
        )
        #expect(try Data(contentsOf: bundleIconURL) == customICNS)

        try originalICNS.write(to: bundleIconURL)
        let healSummary = await MainActor.run {
            let state = AppState(paths: paths, enableWatchers: false)
            return state.healIcons(appPaths: [appURL.path], refreshCache: false)
        }
        #expect(healSummary.repairedPaths == [appURL.path])
        #expect(try Data(contentsOf: bundleIconURL) == customICNS)

        try IconApplier.restoreIcon(forAppAt: appURL.path, paths: paths, options: optIn, refreshCache: false)
        #expect(try Data(contentsOf: bundleIconURL) == originalICNS)
    }

    @Test func neutralinoBundleSyncAndRestoreWorkWhenOptedIn() throws {
        let (base, paths) = try makeSandbox()
        defer { try? FileManager.default.removeItem(at: base) }

        let originalPNG = try makePNG(color: .systemGray, size: 64)
        let customPNG = try makePNG(color: .systemYellow, size: 64)
        let appURL = base.appendingPathComponent("NeuApp.app", isDirectory: true)
        _ = try makeAppBundle(at: appURL, iconData: makeICNS(fromPNG: originalPNG))

        let configJSON = Data(#"{"modes":{"window":{"icon":"/src/icons/app.png"}}}"#.utf8)
        let originalASAR = try makeASAR(entries: [
            "neutralino.config.json": configJSON,
            "src/icons/app.png": originalPNG
        ])
        let neuURL = appURL.appendingPathComponent("Contents/Resources/resources.neu")
        try originalASAR.write(to: neuURL)

        let iconFile = base.appendingPathComponent("new.png")
        try customPNG.write(to: iconFile)

        let optIn = IconsConfig(deepCompatibility: true)
        try IconApplier.applyCustomIcon(imagePath: iconFile.path, toAppAt: appURL.path, paths: paths, options: optIn, refreshCache: false)
        #expect(try Data(contentsOf: neuURL) != originalASAR)

        try IconApplier.restoreIcon(forAppAt: appURL.path, paths: paths, options: optIn, refreshCache: false)
        #expect(try Data(contentsOf: neuURL).range(of: originalPNG) != nil)
    }

    @Test func signedAppPreservesCodeSignature() throws {
        let (base, paths) = try makeSandbox()
        defer { try? FileManager.default.removeItem(at: base) }

        let originalICNS = makeICNS(fromPNG: try makePNG(color: .systemGray, size: 128))
        let customICNS = makeICNS(fromPNG: try makePNG(color: .systemRed, size: 128))
        let appURL = base.appendingPathComponent("SignedApp.app", isDirectory: true)
        let bundleIconURL = try makeAppBundle(at: appURL, iconData: originalICNS, adHocSign: true)

        let iconFile = base.appendingPathComponent("custom.icns")
        try customICNS.write(to: iconFile)

        let optIn = IconsConfig(deepCompatibility: true)
        try IconApplier.applyCustomIcon(imagePath: iconFile.path, toAppAt: appURL.path, paths: paths, options: optIn, refreshCache: false)
        #expect(try Data(contentsOf: bundleIconURL) == originalICNS)

        try IconApplier.restoreIcon(forAppAt: appURL.path, paths: paths, options: optIn, refreshCache: false)
        let verify = ProcessTable.runSync(
            executable: "/usr/bin/codesign",
            arguments: ["--verify", "--deep", "--strict", appURL.path]
        )
        #expect(verify.exitStatus == 0)
    }

    @Test func backupExportAndImportRoundTripRestoresIcon() throws {
        let (base, paths) = try makeSandbox()
        defer { try? FileManager.default.removeItem(at: base) }

        let originalICNS = makeICNS(fromPNG: try makePNG(color: .systemGray, size: 128))
        let customPNG = try makePNG(color: .systemBlue, size: 128)
        let appURL = base.appendingPathComponent("RoundTrip.app", isDirectory: true)
        _ = try makeAppBundle(at: appURL, iconData: originalICNS)

        let iconFile = base.appendingPathComponent("custom.png")
        try customPNG.write(to: iconFile)
        try IconApplier.applyCustomIcon(imagePath: iconFile.path, toAppAt: appURL.path, paths: paths, refreshCache: false)

        let backupDir = base.appendingPathComponent("export", isDirectory: true)
        let exportSummary = try IconBackupArchive.exportBackup(
            to: backupDir,
            ledger: StateLedger.load(from: paths.stateFile),
            paths: paths
        )
        #expect(exportSummary.exportedCount == 1)

        try IconApplier.restoreIcon(forAppAt: appURL.path, paths: paths, refreshCache: false)
        #expect(AppIconManager.inspect(appPath: appURL.path).iconFileExists == false)

        let importSummary = try IconApplier.importBackup(from: backupDir, paths: paths, refreshCache: false)
        #expect(importSummary.appliedPaths == [appURL.path])
        #expect(AppIconManager.inspect(appPath: appURL.path).isHealthy == true)
    }

    @Test @MainActor func appQuitsCompletelyWhenLastWindowCloses() {
        let delegate = AppDelegate()
        #expect(delegate.applicationShouldTerminateAfterLastWindowClosed(NSApp) == true)
    }

    @Test func commandDispatcherHealsBrokenIconWithoutLiveGUI() async throws {
        let (base, paths) = try makeSandbox()
        defer { try? FileManager.default.removeItem(at: base) }

        let originalICNS = makeICNS(fromPNG: try makePNG(color: .systemGray, size: 128))
        let customPNG = try makePNG(color: .systemTeal, size: 128)
        let appURL = base.appendingPathComponent("StandaloneHeal.app", isDirectory: true)
        _ = try makeAppBundle(at: appURL, iconData: originalICNS)
        let iconFile = base.appendingPathComponent("custom.png")
        try customPNG.write(to: iconFile)

        let dispatcher = CommandDispatcher(paths: paths)

        let setResp = await dispatcher.dispatch(RPCRequest(
            method: "icon.set",
            params: ["app": AnyCodable(appURL.path), "image": AnyCodable(iconFile.path)]
        ))
        #expect(setResp.error == nil)
        #expect(AppIconManager.inspect(appPath: appURL.path).isHealthy == true)

        // Simulate app update wiping custom icon metadata.
        AppIconManager.removeCustomIconMetadata(forAppAt: appURL.path)
        #expect(AppIconManager.inspect(appPath: appURL.path).isHealthy == false)

        let healResp = await dispatcher.dispatch(RPCRequest(method: "icon.heal", params: ["refresh": AnyCodable(false)]))
        #expect(healResp.error == nil)
        let repaired = healResp.result?.dictionaryValue?["repaired"]?.arrayValue?.compactMap(\.stringValue) ?? []
        #expect(repaired == [appURL.path])
        #expect(AppIconManager.inspect(appPath: appURL.path).isHealthy == true)
    }

    @Test func localizationTablesMatch1To1() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let enURL = repoRoot.appendingPathComponent("Sources/IconKeepUI/Resources/en.lproj/Localizable.strings")
        let zhURL = repoRoot.appendingPathComponent("Sources/IconKeepUI/Resources/zh-Hans.lproj/Localizable.strings")
        let en = try #require(NSDictionary(contentsOf: enURL) as? [String: String])
        let zh = try #require(NSDictionary(contentsOf: zhURL) as? [String: String])
        #expect(Set(en.keys) == Set(zh.keys))
    }

    @Test func squircleMaskAutoDetectsFullBleedAndPreservesShapedIcons() throws {
        let solidPNG = try makePNG(color: .systemRed, size: 128)
        let img = try #require(NSImage(data: solidPNG))

        // Full-bleed opaque PNG triggers squircle framing; .icns never does.
        #expect(IconApplier.needsSquircleMask(for: img, sourceExtension: "png") == true)
        #expect(IconApplier.needsSquircleMask(for: img, sourceExtension: "icns") == false)

        let masked = IconApplier.squircleIconImage(from: img, targetDimension: 128)
        let tiff = try #require(masked.tiffRepresentation)
        let rep = try #require(NSBitmapImageRep(data: tiff))
        let cornerAlpha = rep.colorAt(x: 0, y: 0)?.alphaComponent ?? 1.0
        let centerAlpha = rep.colorAt(x: 64, y: 64)?.alphaComponent ?? 0.0
        #expect(cornerAlpha == 0.0)
        #expect(centerAlpha > 0.9)

        // Already-shaped PNG with transparent corners must NOT be masked a second time.
        let shapedPNG = try #require(rep.representation(using: .png, properties: [:]))
        let shapedImg = try #require(NSImage(data: shapedPNG))
        #expect(IconApplier.needsSquircleMask(for: shapedImg, sourceExtension: "png") == false)
    }

    @Test @MainActor func mainWindowHasUsableSizeEvenWithCorruptLedgerDimensions() throws {
        let (base, paths) = try makeSandbox()
        defer { try? FileManager.default.removeItem(at: base) }

        var ledger = StateLedger()
        ledger.ui.windowWidth = 1
        ledger.ui.windowHeight = 88
        try ledger.save(to: paths.stateFile)

        let state = AppState(paths: paths, enableWatchers: false)
        let delegate = AppDelegate()
        let window = delegate.buildMainWindow(for: state)
        defer {
            window.delegate = nil
            window.close()
        }

        RunLoop.main.run(until: Date().addingTimeInterval(0.1))

        let contentSize = window.contentRect(forFrameRect: window.frame).size
        #expect(contentSize.width >= 780)
        #expect(contentSize.height >= 520)
        #expect(window.contentMinSize.width >= 780)
        #expect(window.contentMinSize.height >= 520)
        #expect(window.minSize.width >= 780)
        #expect(window.minSize.height >= 520)
    }

    @Test func releaseVersionComparatorHandlesSemver() {
        #expect(GitHubReleaseChecker.isNewerVersion("v0.0.2", than: "0.0.1") == true)
        #expect(GitHubReleaseChecker.isNewerVersion("0.2.0", than: "0.1.9") == true)
        #expect(GitHubReleaseChecker.isNewerVersion("0.0.1", than: "0.0.1") == false)
        #expect(GitHubReleaseChecker.isNewerVersion("0.0.1", than: "0.0.2") == false)
    }
}
