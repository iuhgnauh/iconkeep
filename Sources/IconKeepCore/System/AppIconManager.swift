import CommonCrypto
import Darwin
import Foundation
import Security

public enum AppIconCustomizationState: String, Codable, Sendable, Equatable {
    case defaultIcon
    case managedHealthy
    case managedBroken
    case externalCustom

    var sortOrder: Int {
        switch self {
        case .managedBroken: return 0
        case .managedHealthy: return 1
        case .externalCustom: return 2
        case .defaultIcon: return 3
        }
    }
}

public struct BundleIconSyncResult: Codable, Sendable, Equatable {
    public let relativePath: String
    public let backupPath: String
    public let sha256: String

    public init(relativePath: String, backupPath: String, sha256: String) {
        self.relativePath = relativePath
        self.backupPath = backupPath
        self.sha256 = sha256
    }
}

public struct AppIconHealthStatus: Codable, Sendable, Equatable {
    public var appPath: String
    public var iconSourcePath: String?
    public var appExists: Bool
    public var iconFileExists: Bool
    public var hasResourceFork: Bool
    public var hasFinderCustomFlag: Bool
    public var bundleIconSynced: Bool
    public var isHealthy: Bool

    public init(
        appPath: String,
        iconSourcePath: String?,
        appExists: Bool,
        iconFileExists: Bool,
        hasResourceFork: Bool,
        hasFinderCustomFlag: Bool,
        bundleIconSynced: Bool = true
    ) {
        self.appPath = appPath
        self.iconSourcePath = iconSourcePath
        self.appExists = appExists
        self.iconFileExists = iconFileExists
        self.hasResourceFork = hasResourceFork
        self.hasFinderCustomFlag = hasFinderCustomFlag
        self.bundleIconSynced = bundleIconSynced
        self.isHealthy = appExists && iconFileExists && hasResourceFork && hasFinderCustomFlag && bundleIconSynced
    }
}

public struct DiscoveredAppIconItem: Sendable, Equatable, Identifiable {
    public var id: String { appPath }
    public let appPath: String
    public let displayName: String
    public let bundleIdentifier: String?
    public let customizationState: AppIconCustomizationState
    public let healthStatus: AppIconHealthStatus
    public let isWritable: Bool

    public init(
        appPath: String,
        displayName: String,
        bundleIdentifier: String?,
        customizationState: AppIconCustomizationState,
        healthStatus: AppIconHealthStatus,
        isWritable: Bool
    ) {
        self.appPath = appPath
        self.displayName = displayName
        self.bundleIdentifier = bundleIdentifier
        self.customizationState = customizationState
        self.healthStatus = healthStatus
        self.isWritable = isWritable
    }
}

public enum AppIconManager {
    private static let kHasCustomIconBit: UInt16 = 0x0400
    private static let sfRestrictedFlag: UInt32 = 0x00080000
    private static let supportedIconExtensions = ["icns", "png", "jpg", "jpeg", "tiff", "heic"]
    public static let defaultElevationPrompt = "IconKeep needs administrator privileges to modify this application's icon."

    public static func iconMarkerURL(forAppAt appPath: String) -> URL {
        URL(fileURLWithPath: appPath, isDirectory: true)
            .appendingPathComponent("Icon\r", isDirectory: false)
    }

    public static func inspect(
        appPath: String,
        iconSourcePath: String? = nil,
        bundleIconRelativePath: String? = nil,
        bundleIconSHA256: String? = nil,
        neutralinoIconEntryPath: String? = nil,
        neutralinoIconSHA256: String? = nil,
        checkUnsignedBundleIcon: Bool = false
    ) -> AppIconHealthStatus {
        let fm = FileManager.default
        let appExists = fm.fileExists(atPath: appPath)
        guard appExists else {
            return AppIconHealthStatus(
                appPath: appPath,
                iconSourcePath: iconSourcePath,
                appExists: false,
                iconFileExists: false,
                hasResourceFork: false,
                hasFinderCustomFlag: false,
                bundleIconSynced: true
            )
        }

        let iconURL = iconMarkerURL(forAppAt: appPath)
        let iconFileExists = fm.fileExists(atPath: iconURL.path)
        let hasFork = iconFileExists && hasNonEmptyResourceFork(at: iconURL.path)
        let hasFlag = hasFinderCustomIconFlag(at: appPath)
        let bundleSynced = isBundleIconSynced(
            forAppAt: appPath,
            bundleIconRelativePath: bundleIconRelativePath,
            bundleIconSHA256: bundleIconSHA256,
            checkUnsignedBundleIcon: checkUnsignedBundleIcon
        ) && NeutralinoIconPatcher.isSynced(
            forAppAt: appPath,
            entryPath: neutralinoIconEntryPath,
            expectedSHA256: neutralinoIconSHA256,
            checkUnsignedBundleIcon: checkUnsignedBundleIcon
        )

        return AppIconHealthStatus(
            appPath: appPath,
            iconSourcePath: iconSourcePath,
            appExists: true,
            iconFileExists: iconFileExists,
            hasResourceFork: hasFork,
            hasFinderCustomFlag: hasFlag,
            bundleIconSynced: bundleSynced
        )
    }

    public static func inspect(
        record: ModifiedAppIconRecord,
        checkUnsignedBundleIcon: Bool = false
    ) -> AppIconHealthStatus {
        inspect(
            appPath: record.appPath,
            iconSourcePath: record.iconSourcePath,
            bundleIconRelativePath: record.bundleIconRelativePath,
            bundleIconSHA256: record.bundleIconSHA256,
            neutralinoIconEntryPath: record.neutralinoIconEntryPath,
            neutralinoIconSHA256: record.neutralinoIconSHA256,
            checkUnsignedBundleIcon: checkUnsignedBundleIcon
        )
    }

    public static func verifyAll(
        ledger: StateLedger,
        checkUnsignedBundleIcon: Bool = false
    ) -> [AppIconHealthStatus] {
        ledger.systemMutations.modifiedAppIcons.map { record in
            inspect(record: record, checkUnsignedBundleIcon: checkUnsignedBundleIcon)
        }
    }

    public static func discoverInstalledApplications(
        searchDirectories: [URL]? = nil,
        ledger: StateLedger,
        checkUnsignedBundleIcon: Bool = false
    ) -> [DiscoveredAppIconItem] {
        let fm = FileManager.default
        let dirs = searchDirectories ?? defaultApplicationDirectories()
        var candidateURLs = collectApplications(in: dirs)

        var seenPaths = Set(candidateURLs.map { $0.standardizedFileURL.path })
        for record in ledger.systemMutations.modifiedAppIcons {
            let standardized = URL(fileURLWithPath: record.appPath).standardizedFileURL
            if fm.fileExists(atPath: standardized.path), seenPaths.insert(standardized.path).inserted {
                candidateURLs.append(standardized)
            }
        }

        let managedByPath = Dictionary(
            ledger.systemMutations.modifiedAppIcons.map {
                (URL(fileURLWithPath: $0.appPath).standardizedFileURL.path, $0)
            },
            uniquingKeysWith: { _, latest in latest }
        )

        var items: [DiscoveredAppIconItem] = []
        var visited = Set<String>()

        for appURL in candidateURLs {
            let appPath = appURL.standardizedFileURL.path
            guard visited.insert(appPath).inserted else { continue }
            guard !isSymbolicLink(at: appURL), !isSIPProtectedApp(appPath) else { continue }

            let managedRecord = managedByPath[appPath]
            let health: AppIconHealthStatus
            if let managedRecord {
                health = inspect(record: managedRecord, checkUnsignedBundleIcon: checkUnsignedBundleIcon)
            } else {
                health = inspect(appPath: appPath)
            }

            let customizationState: AppIconCustomizationState
            if managedRecord != nil {
                customizationState = health.isHealthy ? .managedHealthy : .managedBroken
            } else if health.iconFileExists && health.hasResourceFork {
                customizationState = .externalCustom
            } else {
                customizationState = .defaultIcon
            }

            let meta = resolveApplicationMetadata(for: appURL)
            items.append(
                DiscoveredAppIconItem(
                    appPath: appPath,
                    displayName: meta.displayName,
                    bundleIdentifier: meta.bundleIdentifier,
                    customizationState: customizationState,
                    healthStatus: health,
                    isWritable: isAppBundleWritable(appPath)
                )
            )
        }

        return items.sorted { lhs, rhs in
            if lhs.customizationState.sortOrder != rhs.customizationState.sortOrder {
                return lhs.customizationState.sortOrder < rhs.customizationState.sortOrder
            }
            return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        }
    }

    public static func hasNonEmptyResourceFork(at path: String) -> Bool {
        let len = getxattr(path, "com.apple.ResourceFork", nil, 0, 0, 0)
        return len > 0
    }

    public static func extractICNSDataFromResourceFork(forAppAt appPath: String) -> Data? {
        let iconPath = iconMarkerURL(forAppAt: appPath).path
        let len = getxattr(iconPath, "com.apple.ResourceFork", nil, 0, 0, 0)
        guard len > 24 else { return nil }

        var buf = [UInt8](repeating: 0, count: len)
        let readLen = getxattr(iconPath, "com.apple.ResourceFork", &buf, buf.count, 0, 0)
        guard readLen == len else { return nil }

        let dataOffset = Int(readUInt32BE(buf, at: 0))
        guard dataOffset >= 16, dataOffset + 8 <= readLen else { return nil }

        let payloadLength = Int(readUInt32BE(buf, at: dataOffset))
        let payloadStart = dataOffset + 4
        guard payloadLength >= 8, payloadStart + payloadLength <= readLen else { return nil }

        guard buf[payloadStart] == 0x69,
              buf[payloadStart + 1] == 0x63,
              buf[payloadStart + 2] == 0x6E,
              buf[payloadStart + 3] == 0x73 else {
            return nil
        }

        return Data(buf[payloadStart..<(payloadStart + payloadLength)])
    }

    public static func hasFinderCustomIconFlag(at path: String) -> Bool {
        var buf = [UInt8](repeating: 0, count: 32)
        let len = getxattr(path, "com.apple.FinderInfo", &buf, buf.count, 0, 0)
        guard len >= 10 else { return false }
        let flags = (UInt16(buf[8]) << 8) | UInt16(buf[9])
        return (flags & kHasCustomIconBit) != 0
    }

    @discardableResult
    public static func setFinderCustomIconFlag(at path: String, enabled: Bool) -> Bool {
        var buf = [UInt8](repeating: 0, count: 32)
        let len = getxattr(path, "com.apple.FinderInfo", &buf, buf.count, 0, 0)
        if len < 0 && !enabled {
            return true
        }
        var flags: UInt16 = len >= 10 ? ((UInt16(buf[8]) << 8) | UInt16(buf[9])) : 0
        if enabled {
            flags |= kHasCustomIconBit
        } else {
            flags &= ~kHasCustomIconBit
        }
        buf[8] = UInt8((flags >> 8) & 0xff)
        buf[9] = UInt8(flags & 0xff)
        return setxattr(path, "com.apple.FinderInfo", &buf, buf.count, 0, 0) == 0
    }

    @discardableResult
    public static func healFinderFlagIfNeeded(appPath: String) -> Bool {
        let status = inspect(appPath: appPath)
        guard status.appExists, status.iconFileExists, status.hasResourceFork else {
            return false
        }
        if !status.hasFinderCustomFlag {
            return setFinderCustomIconFlag(at: appPath, enabled: true)
        }
        return true
    }

    public static func removeCustomIconMetadata(forAppAt appPath: String) {
        let iconURL = iconMarkerURL(forAppAt: appPath)
        if FileManager.default.fileExists(atPath: iconURL.path) {
            try? FileManager.default.removeItem(at: iconURL)
        }
        _ = setFinderCustomIconFlag(at: appPath, enabled: false)
    }

    public static func isSIPProtectedApp(_ appPath: String) -> Bool {
        let standardized = URL(fileURLWithPath: appPath).standardizedFileURL.path
        let resolved = URL(fileURLWithPath: appPath).resolvingSymlinksInPath().path
        if standardized.hasPrefix("/System/") || resolved.hasPrefix("/System/") {
            return true
        }
        if getxattr(standardized, "com.apple.rootless", nil, 0, 0, XATTR_NOFOLLOW) >= 0
            || getxattr(resolved, "com.apple.rootless", nil, 0, 0, 0) >= 0 {
            return true
        }
        var st = stat()
        if lstat(standardized, &st) == 0, (st.st_flags & sfRestrictedFlag) != 0 {
            return true
        }
        if stat(resolved, &st) == 0, (st.st_flags & sfRestrictedFlag) != 0 {
            return true
        }
        return false
    }

    public static func isAppBundleWritable(_ appPath: String) -> Bool {
        guard !isSIPProtectedApp(appPath) else { return false }
        guard access(appPath, W_OK) == 0 else { return false }
        let iconPath = iconMarkerURL(forAppAt: appPath).path
        if FileManager.default.fileExists(atPath: iconPath) {
            return access(iconPath, W_OK) == 0
        }
        return true
    }

    /// Grants current user write access only on the top-level `.app` directory (and existing `Icon\r`),
    /// preserving `Contents/` / `Wrapper/` sealed code signatures.
    public static func grantTopLevelWriteAccess(
        forAppAt appPath: String,
        prompt: String = AppIconManager.defaultElevationPrompt
    ) -> Bool {
        guard !isSIPProtectedApp(appPath) else { return false }
        if isAppBundleWritable(appPath) {
            return true
        }

        let username = NSUserName()
        guard !username.isEmpty else { return false }
        let uid = getuid()

        let fm = FileManager.default
        let askpassURL = fm.temporaryDirectory
            .appendingPathComponent("iconkeep-askpass-\(UUID().uuidString).sh", isDirectory: false)
        let askpassScript = """
        #!/bin/sh
        exec /usr/bin/osascript - "$ICONKEEP_ASKPASS_PROMPT" <<'APPLESCRIPT'
        on run argv
            set promptText to item 1 of argv
            return text returned of (display dialog promptText default answer "" with hidden answer with title "IconKeep" with icon caution)
        end run
        APPLESCRIPT
        """
        do {
            try Data(askpassScript.utf8).write(to: askpassURL, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: askpassURL.path)
        } catch {
            try? fm.removeItem(at: askpassURL)
            return false
        }
        defer { try? fm.removeItem(at: askpassURL) }

        let aclRule = "user:\(username) allow list,add_file,search,delete,add_subdirectory,delete_child,readattr,writeattr,readextattr,writeextattr,readsecurity"
        var commands = [
            "/usr/sbin/chown \(uid):admin \(shellQuoted(appPath))",
            "/bin/chmod u+rwx \(shellQuoted(appPath))",
            "(/bin/chmod +a \(shellQuoted(aclRule)) \(shellQuoted(appPath)) 2>/dev/null || true)"
        ]

        let iconPath = iconMarkerURL(forAppAt: appPath).path
        if fm.fileExists(atPath: iconPath) {
            commands.append("/usr/sbin/chown \(uid):admin \(shellQuoted(iconPath))")
            commands.append("/bin/chmod u+rw \(shellQuoted(iconPath))")
        }

        let shellCommand = commands.joined(separator: " && ")
        let result = ProcessTable.runSync(
            executable: "/usr/bin/sudo",
            arguments: ["-A", "/bin/sh", "-c", shellCommand],
            extraEnvironment: [
                "SUDO_ASKPASS": askpassURL.path,
                "ICONKEEP_ASKPASS_PROMPT": prompt
            ],
            captureOutput: true,
            mergeStderr: true
        )
        guard result.exitStatus == 0 else {
            return false
        }
        return isAppBundleWritable(appPath)
    }

    public static func syncGhosttyRuntimeIconConfig(
        forAppAt appPath: String,
        iconSourcePath: String?,
        configDir: URL? = nil
    ) {
        let appURL = URL(fileURLWithPath: appPath)
        let isGhostty = appURL.deletingPathExtension().lastPathComponent.lowercased() == "ghostty"
            || Bundle(url: appURL)?.bundleIdentifier == "com.mitchellh.ghostty"
        guard isGhostty else { return }

        let fm = FileManager.default
        let ghosttyDir = configDir ?? fm.homeDirectoryForCurrentUser.appendingPathComponent(".config/ghostty", isDirectory: true)
        guard fm.fileExists(atPath: ghosttyDir.path) else { return }

        let localFile = ghosttyDir.appendingPathComponent("config.local", isDirectory: false)
        let mainGhosttyFile = ghosttyDir.appendingPathComponent("config.ghostty", isDirectory: false)
        let legacyFile = ghosttyDir.appendingPathComponent("config", isDirectory: false)

        let referencesLocal = [mainGhosttyFile, legacyFile].contains { file in
            (try? String(contentsOf: file, encoding: .utf8))?.contains("config.local") == true
        }

        let targetFile: URL
        if fm.fileExists(atPath: localFile.path) || referencesLocal {
            targetFile = localFile
        } else if fm.fileExists(atPath: legacyFile.path) {
            targetFile = legacyFile
        } else if fm.fileExists(atPath: mainGhosttyFile.path) {
            targetFile = mainGhosttyFile
        } else {
            return
        }

        let existing = (try? String(contentsOf: targetFile, encoding: .utf8)) ?? ""
        var lines = existing.components(separatedBy: .newlines).filter { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") {
                return true
            }
            guard let eqIdx = trimmed.firstIndex(of: "=") else {
                return true
            }
            let key = trimmed[..<eqIdx].trimmingCharacters(in: .whitespaces)
            return key != "macos-icon" && key != "macos-custom-icon"
        }

        while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            lines.removeLast()
        }

        if let iconSourcePath, !iconSourcePath.isEmpty {
            let escaped = iconSourcePath.replacingOccurrences(of: "\"", with: "\\\"")
            lines.append("macos-icon = custom")
            lines.append("macos-custom-icon = \"\(escaped)\"")
        }

        let output = lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
        try? Data(output.utf8).write(to: targetFile, options: .atomic)
    }

    public static func syncKittyRuntimeIcon(
        forAppAt appPath: String,
        icnsData: Data?,
        configDir: URL? = nil
    ) {
        let appURL = URL(fileURLWithPath: appPath)
        let isKitty = appURL.deletingPathExtension().lastPathComponent.lowercased() == "kitty"
            || Bundle(url: appURL)?.bundleIdentifier == "net.kovidgoyal.kitty"
        guard isKitty else { return }

        let fm = FileManager.default
        let kittyDir: URL
        if let configDir {
            kittyDir = configDir
        } else if let xdg = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"], !xdg.isEmpty {
            kittyDir = URL(fileURLWithPath: XDGPaths.expandTilde(xdg), isDirectory: true)
                .appendingPathComponent("kitty", isDirectory: true)
        } else {
            kittyDir = fm.homeDirectoryForCurrentUser.appendingPathComponent(".config/kitty", isDirectory: true)
        }
        guard fm.fileExists(atPath: kittyDir.path) else { return }

        let targetFile = kittyDir.appendingPathComponent("kitty.app.icns", isDirectory: false)
        if isSymbolicLink(at: targetFile) { return }

        if let icnsData {
            guard isValidICNSData(icnsData) else { return }
            try? icnsData.write(to: targetFile, options: .atomic)
        } else if fm.fileExists(atPath: targetFile.path) {
            try? fm.removeItem(at: targetFile)
        }
    }

    public static func isUnsignedAppBundle(_ appPath: String) -> Bool {
        guard !isSIPProtectedApp(appPath) else { return false }
        let appURL = URL(fileURLWithPath: appPath, isDirectory: true).standardizedFileURL
        let codeSigDir = appURL.appendingPathComponent("Contents/_CodeSignature", isDirectory: true)
        if FileManager.default.fileExists(atPath: codeSigDir.path) {
            return false
        }

        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(appURL as CFURL, [], &staticCode) == errSecSuccess,
              let code = staticCode else {
            return false
        }

        let validity = SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSBasicValidateOnly), nil)
        guard validity == errSecCSUnsigned else {
            return false
        }

        var info: CFDictionary?
        if SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
           let dict = info as? [String: Any],
           dict[kSecCodeInfoUnique as String] != nil {
            return false
        }
        return true
    }

    public static func resolveBundleIconRelativePath(forAppAt appPath: String) -> String? {
        let appURL = URL(fileURLWithPath: appPath, isDirectory: true).standardizedFileURL
        let infoPlistURL = appURL.appendingPathComponent("Contents/Info.plist", isDirectory: false)
        guard let plistData = try? Data(contentsOf: infoPlistURL),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any],
              let rawIconFile = plist["CFBundleIconFile"] as? String else {
            return nil
        }

        let trimmed = rawIconFile.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let fileName = trimmed.lowercased().hasSuffix(".icns") ? trimmed : "\(trimmed).icns"
        let relativePath = "Contents/Resources/\(fileName)"

        guard let targetURL = validatedBundleResourceURL(forAppAt: appURL, relativePath: relativePath) else {
            return nil
        }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: targetURL.path, isDirectory: &isDir),
              !isDir.boolValue,
              !isSymbolicLink(at: targetURL) else {
            return nil
        }
        return relativePath
    }

    static func resolveOrCreateOriginalBackup(
        currentData: Data,
        currentHash: String,
        existingBackupPath: String?,
        previousAppliedHash: String?,
        backupFileName: String,
        iconsDir: URL
    ) -> String? {
        let fm = FileManager.default
        if let existingBackupPath,
           !existingBackupPath.isEmpty,
           fm.fileExists(atPath: existingBackupPath),
           let previousAppliedHash,
           currentHash == previousAppliedHash {
            return existingBackupPath
        }
        let originalsDir = iconsDir.appendingPathComponent("originals", isDirectory: true)
        do {
            try fm.createDirectory(at: originalsDir, withIntermediateDirectories: true)
            let backupURL = originalsDir.appendingPathComponent(backupFileName, isDirectory: false)
            try currentData.write(to: backupURL, options: .atomic)
            return backupURL.path
        } catch {
            return nil
        }
    }

    @discardableResult
    public static func syncUnsignedBundleIcon(
        forAppAt appPath: String,
        icnsData: Data,
        existingRecord: ModifiedAppIconRecord?,
        iconsDir: URL
    ) -> BundleIconSyncResult? {
        guard isValidICNSData(icnsData),
              isUnsignedAppBundle(appPath),
              let relativePath = resolveBundleIconRelativePath(forAppAt: appPath) else {
            return nil
        }

        let appURL = URL(fileURLWithPath: appPath, isDirectory: true).standardizedFileURL
        guard let targetURL = validatedBundleResourceURL(forAppAt: appURL, relativePath: relativePath),
              access(targetURL.path, W_OK) == 0,
              let currentData = try? Data(contentsOf: targetURL) else {
            return nil
        }

        let currentHash = sha256Hex(of: currentData)
        let pathTag = String(sha256Hex(of: Data(appURL.path.utf8)).prefix(8))
        let backupName = "\(sanitizedArchiveBaseName(forAppAt: appPath))-\(pathTag).icns"
        guard let backupPath = resolveOrCreateOriginalBackup(
            currentData: currentData,
            currentHash: currentHash,
            existingBackupPath: existingRecord?.bundleIconBackupPath,
            previousAppliedHash: existingRecord?.bundleIconSHA256,
            backupFileName: backupName,
            iconsDir: iconsDir
        ) else {
            return nil
        }

        do {
            try icnsData.write(to: targetURL, options: .atomic)
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: targetURL.path)
            return BundleIconSyncResult(relativePath: relativePath, backupPath: backupPath, sha256: sha256Hex(of: icnsData))
        } catch {
            return nil
        }
    }

    public static func restoreUnsignedBundleIcon(for record: ModifiedAppIconRecord) {
        NeutralinoIconPatcher.restore(for: record)

        guard let relativePath = record.bundleIconRelativePath,
              let backupPath = record.bundleIconBackupPath,
              !backupPath.isEmpty else {
            return
        }

        let fm = FileManager.default
        let backupURL = URL(fileURLWithPath: backupPath)
        guard fm.fileExists(atPath: backupURL.path) else { return }

        let appURL = URL(fileURLWithPath: record.appPath, isDirectory: true).standardizedFileURL
        guard isUnsignedAppBundle(appURL.path),
              let targetURL = validatedBundleResourceURL(forAppAt: appURL, relativePath: relativePath),
              fm.fileExists(atPath: targetURL.path),
              !isSymbolicLink(at: targetURL),
              access(targetURL.path, W_OK) == 0,
              let originalData = try? Data(contentsOf: backupURL) else {
            return
        }

        if (try? originalData.write(to: targetURL, options: .atomic)) != nil {
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: targetURL.path)
            try? fm.removeItem(at: backupURL)
        }
    }

    public static func recordModifiedIcon(
        appPath: String,
        iconSourcePath: String,
        bundleIcon: BundleIconSyncResult? = nil,
        neutralinoIcon: BundleIconSyncResult? = nil,
        ledger: inout StateLedger
    ) {
        ledger.systemMutations.modifiedAppIcons.removeAll { $0.appPath == appPath }
        ledger.systemMutations.modifiedAppIcons.append(
            ModifiedAppIconRecord(
                appPath: appPath,
                iconSourcePath: iconSourcePath,
                modifiedAt: Date(),
                bundleIconRelativePath: bundleIcon?.relativePath,
                bundleIconBackupPath: bundleIcon?.backupPath,
                bundleIconSHA256: bundleIcon?.sha256,
                neutralinoIconEntryPath: neutralinoIcon?.relativePath,
                neutralinoIconBackupPath: neutralinoIcon?.backupPath,
                neutralinoIconSHA256: neutralinoIcon?.sha256
            )
        )
    }

    public static func removeModifiedIconRecord(appPath: String, ledger: inout StateLedger) {
        ledger.systemMutations.modifiedAppIcons.removeAll { $0.appPath == appPath }
    }

    public static func resolveIconSourcePath(
        forAppAt appPath: String,
        recordedSourcePath: String?,
        in iconsDir: URL
    ) -> String? {
        let fm = FileManager.default
        if let recorded = recordedSourcePath, !recorded.isEmpty {
            let expanded = XDGPaths.expandTilde(recorded)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: expanded, isDirectory: &isDir), !isDir.boolValue {
                return expanded
            }
            let fileName = URL(fileURLWithPath: expanded).lastPathComponent
            if !fileName.isEmpty && fileName != "/" {
                let fallback = iconsDir.appendingPathComponent(fileName, isDirectory: false)
                var fallbackIsDir: ObjCBool = false
                if fm.fileExists(atPath: fallback.path, isDirectory: &fallbackIsDir), !fallbackIsDir.boolValue {
                    return fallback.path
                }
            }
        }

        let appBaseName = sanitizedArchiveBaseName(forAppAt: appPath)
        for ext in supportedIconExtensions {
            let candidate = iconsDir.appendingPathComponent("\(appBaseName).\(ext)", isDirectory: false)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: candidate.path, isDirectory: &isDir), !isDir.boolValue {
                return candidate.path
            }
        }
        return nil
    }

    public static func sanitizedArchiveBaseName(forAppAt appPath: String) -> String {
        let raw = URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent
        let cleaned = raw
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "App" : cleaned
    }

    public static func touchAndRegisterApp(_ appPath: String) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: appPath)
        let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
        if FileManager.default.fileExists(atPath: lsregister) {
            _ = ProcessTable.runSync(executable: lsregister, arguments: ["-f", appPath])
        }
    }

    public static func refreshSystemIconCaches(appPaths: [String] = []) {
        for appPath in appPaths {
            touchAndRegisterApp(appPath)
        }
        removeDockIconCacheFile()
        _ = ProcessTable.runSync(executable: "/usr/bin/killall", arguments: ["iconservicesagent"])
        _ = ProcessTable.runSync(executable: "/usr/bin/killall", arguments: ["Dock"])
    }

    private static func defaultApplicationDirectories() -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/Applications/Utilities", isDirectory: true),
            home.appendingPathComponent("Applications", isDirectory: true)
        ]
    }

    private static func collectApplications(in dirs: [URL]) -> [URL] {
        let fm = FileManager.default
        var results: [URL] = []
        for dir in dirs {
            guard let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            for item in items {
                if item.pathExtension == "app" {
                    results.append(item)
                } else if !isSymbolicLink(at: item) {
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: item.path, isDirectory: &isDir), isDir.boolValue,
                       let subItems = try? fm.contentsOfDirectory(
                           at: item,
                           includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                           options: [.skipsHiddenFiles]
                       ) {
                        results.append(contentsOf: subItems.filter { $0.pathExtension == "app" })
                    }
                }
            }
        }
        return results
    }

    private static func resolveApplicationMetadata(for appURL: URL) -> (displayName: String, bundleIdentifier: String?) {
        let bundle = Bundle(url: appURL)
        let info = bundle?.infoDictionary
        let candidate = (info?["CFBundleDisplayName"] as? String)
            ?? (info?["CFBundleName"] as? String)
            ?? FileManager.default.displayName(atPath: appURL.path)

        var displayName = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        if displayName.lowercased().hasSuffix(".app") {
            displayName = String(displayName.dropLast(4))
        }
        if displayName.isEmpty {
            displayName = appURL.deletingPathExtension().lastPathComponent
        }
        return (displayName, bundle?.bundleIdentifier)
    }

    private static func isSymbolicLink(at url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey])
        return values?.isSymbolicLink == true
    }

    private static func readUInt32BE(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }

    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func isBundleIconSynced(
        forAppAt appPath: String,
        bundleIconRelativePath: String?,
        bundleIconSHA256: String?,
        checkUnsignedBundleIcon: Bool
    ) -> Bool {
        let appURL = URL(fileURLWithPath: appPath, isDirectory: true).standardizedFileURL
        if let relativePath = bundleIconRelativePath, let expectedHash = bundleIconSHA256 {
            guard isUnsignedAppBundle(appURL.path) else {
                return true
            }
            guard let targetURL = validatedBundleResourceURL(forAppAt: appURL, relativePath: relativePath),
                  let currentData = try? Data(contentsOf: targetURL) else {
                return false
            }
            return sha256Hex(of: currentData) == expectedHash
        }

        if checkUnsignedBundleIcon,
           isUnsignedAppBundle(appURL.path),
           let relativePath = resolveBundleIconRelativePath(forAppAt: appURL.path),
           let targetURL = validatedBundleResourceURL(forAppAt: appURL, relativePath: relativePath),
           access(targetURL.path, W_OK) == 0 {
            return false
        }

        return true
    }

    private static func validatedBundleResourceURL(forAppAt appURL: URL, relativePath: String) -> URL? {
        let resourcesDir = appURL.appendingPathComponent("Contents/Resources", isDirectory: true).standardizedFileURL
        let candidate = appURL.appendingPathComponent(relativePath, isDirectory: false).standardizedFileURL
        let prefix = resourcesDir.path.hasSuffix("/") ? resourcesDir.path : resourcesDir.path + "/"
        guard candidate.path.hasPrefix(prefix) else {
            return nil
        }
        return candidate
    }

    private static func isValidICNSData(_ data: Data) -> Bool {
        guard data.count >= 8 else { return false }
        return data[data.startIndex] == 0x69
            && data[data.startIndex + 1] == 0x63
            && data[data.startIndex + 2] == 0x6E
            && data[data.startIndex + 3] == 0x73
    }

    static func sha256Hex(of data: Data) -> String {
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { raw in
            _ = CC_SHA256(raw.baseAddress, CC_LONG(data.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func removeDockIconCacheFile() {
        var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
        let len = confstr(_CS_DARWIN_USER_CACHE_DIR, &buf, buf.count)
        guard len > 0 else { return }
        let cachePath = buf.withUnsafeBufferPointer { ptr -> String in
            guard let base = ptr.baseAddress else { return "" }
            return String(cString: base)
        }
        guard !cachePath.isEmpty else { return }
        let cacheURL = URL(fileURLWithPath: cachePath)
        try? FileManager.default.removeItem(at: cacheURL.appendingPathComponent("com.apple.dock.iconcache"))
    }
}
