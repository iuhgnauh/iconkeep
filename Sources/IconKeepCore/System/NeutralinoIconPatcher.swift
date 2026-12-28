import Darwin
import Foundation

public enum NeutralinoIconPatcher {
    public static func sync(
        forAppAt appPath: String,
        pngData: Data,
        existingRecord: ModifiedAppIconRecord?,
        iconsDir: URL
    ) -> BundleIconSyncResult? {
        guard isValidPNGData(pngData),
              AppIconManager.isUnsignedAppBundle(appPath),
              let neuURL = writableResourcesNeuURL(forAppAt: appPath),
              let currentNeu = try? Data(contentsOf: neuURL),
              let entryPath = resolveWindowIconEntryPath(in: currentNeu),
              let currentIconData = extractEntry(at: entryPath, from: currentNeu) else {
            return nil
        }

        let currentHash = sha256Hex(currentIconData)
        let pathTag = String(sha256Hex(Data(neuURL.path.utf8)).prefix(8))
        let backupName = "\(AppIconManager.sanitizedArchiveBaseName(forAppAt: appPath))-\(pathTag)-neu.png"
        guard let backupPath = AppIconManager.resolveOrCreateOriginalBackup(
            currentData: currentIconData,
            currentHash: currentHash,
            existingBackupPath: existingRecord?.neutralinoIconBackupPath,
            previousAppliedHash: existingRecord?.neutralinoIconSHA256,
            backupFileName: backupName,
            iconsDir: iconsDir
        ), let patchedNeu = replaceEntry(at: entryPath, with: pngData, in: currentNeu) else {
            return nil
        }

        do {
            try patchedNeu.write(to: neuURL, options: .atomic)
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: neuURL.path)
            return BundleIconSyncResult(relativePath: entryPath, backupPath: backupPath, sha256: sha256Hex(pngData))
        } catch {
            return nil
        }
    }

    public static func restore(for record: ModifiedAppIconRecord) {
        guard let entryPath = record.neutralinoIconEntryPath,
              let backupPath = record.neutralinoIconBackupPath,
              !backupPath.isEmpty else {
            return
        }

        let fm = FileManager.default
        let backupURL = URL(fileURLWithPath: backupPath)
        guard fm.fileExists(atPath: backupURL.path),
              AppIconManager.isUnsignedAppBundle(record.appPath),
              let neuURL = writableResourcesNeuURL(forAppAt: record.appPath),
              let currentNeu = try? Data(contentsOf: neuURL),
              let originalIcon = try? Data(contentsOf: backupURL),
              let restoredNeu = replaceEntry(at: entryPath, with: originalIcon, in: currentNeu) else {
            return
        }

        if (try? restoredNeu.write(to: neuURL, options: .atomic)) != nil {
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: neuURL.path)
            try? fm.removeItem(at: backupURL)
        }
    }

    public static func isSynced(
        forAppAt appPath: String,
        entryPath: String?,
        expectedSHA256: String?,
        checkUnsignedBundleIcon: Bool
    ) -> Bool {
        if let entryPath, let expectedSHA256 {
            guard AppIconManager.isUnsignedAppBundle(appPath) else { return true }
            guard let neuURL = resourcesNeuURL(forAppAt: appPath),
                  let neuData = try? Data(contentsOf: neuURL),
                  let currentIcon = extractEntry(at: entryPath, from: neuData) else {
                return false
            }
            return sha256Hex(currentIcon) == expectedSHA256
        }

        if checkUnsignedBundleIcon,
           AppIconManager.isUnsignedAppBundle(appPath),
           let neuURL = writableResourcesNeuURL(forAppAt: appPath),
           let neuData = try? Data(contentsOf: neuURL),
           resolveWindowIconEntryPath(in: neuData) != nil {
            return false
        }

        return true
    }

    static func resolveWindowIconEntryPath(in asarData: Data) -> String? {
        guard let cfgData = extractEntry(at: "neutralino.config.json", from: asarData),
              let cfg = try? JSONSerialization.jsonObject(with: cfgData) as? [String: Any],
              let modes = cfg["modes"] as? [String: Any],
              let window = modes["window"] as? [String: Any],
              let rawIcon = window["icon"] as? String else {
            return nil
        }
        let cleaned = rawIcon.trimmingCharacters(in: CharacterSet(charactersIn: "/ \t\r\n"))
        guard !cleaned.isEmpty, extractEntry(at: cleaned, from: asarData) != nil else {
            return nil
        }
        return cleaned
    }

    static func extractEntry(at entryPath: String, from asarData: Data) -> Data? {
        guard let (header, payloadBase) = parseASAR(asarData) else { return nil }
        var current: [String: Any] = header
        let components = entryPath.split(separator: "/").map(String.init)
        guard !components.isEmpty else { return nil }

        for (index, comp) in components.enumerated() {
            guard let files = current["files"] as? [String: Any],
                  let next = files[comp] as? [String: Any] else {
                return nil
            }
            if index == components.count - 1 {
                guard let offsetStr = next["offset"] as? String,
                      let offset = Int(offsetStr),
                      let size = next["size"] as? Int,
                      offset >= 0, size >= 0,
                      payloadBase + offset + size <= asarData.count else {
                    return nil
                }
                let start = asarData.startIndex + payloadBase + offset
                return asarData[start..<(start + size)]
            }
            current = next
        }
        return nil
    }

    static func replaceEntry(at entryPath: String, with replacement: Data, in asarData: Data) -> Data? {
        guard let (header, payloadBase) = parseASAR(asarData) else { return nil }
        var newPayload = Data()
        var replaced = false

        func rebuild(node: [String: Any], prefix: String) -> [String: Any]? {
            guard let files = node["files"] as? [String: Any] else { return nil }
            var rebuiltFiles: [String: Any] = [:]
            for key in files.keys.sorted() {
                guard let child = files[key] as? [String: Any] else { return nil }
                let path = prefix.isEmpty ? key : "\(prefix)/\(key)"
                if child["files"] != nil {
                    guard let sub = rebuild(node: child, prefix: path) else { return nil }
                    rebuiltFiles[key] = sub
                } else {
                    let bytes: Data
                    if path == entryPath {
                        bytes = replacement
                        replaced = true
                    } else {
                        guard let offsetStr = child["offset"] as? String,
                              let offset = Int(offsetStr),
                              let size = child["size"] as? Int,
                              offset >= 0, size >= 0,
                              payloadBase + offset + size <= asarData.count else {
                            return nil
                        }
                        let start = asarData.startIndex + payloadBase + offset
                        bytes = asarData[start..<(start + size)]
                    }
                    var updated = child
                    updated["offset"] = String(newPayload.count)
                    updated["size"] = bytes.count
                    newPayload.append(bytes)
                    rebuiltFiles[key] = updated
                }
            }
            return ["files": rebuiltFiles]
        }

        guard let rebuiltHeader = rebuild(node: header, prefix: ""),
              replaced,
              let jsonBytes = try? JSONSerialization.data(withJSONObject: rebuiltHeader, options: [.sortedKeys]) else {
            return nil
        }

        let pad = (4 - (jsonBytes.count % 4)) % 4
        let u2 = UInt32(4 + jsonBytes.count + pad)
        let u1 = UInt32(4) + u2
        var out = Data(capacity: 16 + jsonBytes.count + pad + newPayload.count)
        appendUInt32LE(4, to: &out)
        appendUInt32LE(u1, to: &out)
        appendUInt32LE(u2, to: &out)
        appendUInt32LE(UInt32(jsonBytes.count), to: &out)
        out.append(jsonBytes)
        if pad > 0 {
            out.append(Data(repeating: 0, count: pad))
        }
        out.append(newPayload)
        return out
    }

    private static func parseASAR(_ data: Data) -> (header: [String: Any], payloadBase: Int)? {
        guard data.count >= 16 else { return nil }
        let u0 = readUInt32LE(data, at: 0)
        let u1 = Int(readUInt32LE(data, at: 4))
        let jsonLen = Int(readUInt32LE(data, at: 12))
        let payloadBase = 8 + u1
        guard u0 == 4, jsonLen > 0, 16 + jsonLen <= payloadBase, payloadBase <= data.count else {
            return nil
        }
        let jsonSlice = data[(data.startIndex + 16)..<(data.startIndex + 16 + jsonLen)]
        guard let header = try? JSONSerialization.jsonObject(with: jsonSlice) as? [String: Any] else {
            return nil
        }
        return (header, payloadBase)
    }

    private static func resourcesNeuURL(forAppAt appPath: String) -> URL? {
        let url = URL(fileURLWithPath: appPath, isDirectory: true)
            .standardizedFileURL
            .appendingPathComponent("Contents/Resources/resources.neu", isDirectory: false)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
              !isDir.boolValue,
              (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else {
            return nil
        }
        return url
    }

    private static func writableResourcesNeuURL(forAppAt appPath: String) -> URL? {
        guard let url = resourcesNeuURL(forAppAt: appPath), access(url.path, W_OK) == 0 else {
            return nil
        }
        return url
    }

    private static func isValidPNGData(_ data: Data) -> Bool {
        data.count >= 8
            && data[data.startIndex] == 0x89
            && data[data.startIndex + 1] == 0x50
            && data[data.startIndex + 2] == 0x4E
            && data[data.startIndex + 3] == 0x47
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        let i = data.startIndex + offset
        return UInt32(data[i])
            | (UInt32(data[i + 1]) << 8)
            | (UInt32(data[i + 2]) << 16)
            | (UInt32(data[i + 3]) << 24)
    }

    private static func appendUInt32LE(_ value: UInt32, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func sha256Hex(_ data: Data) -> String {
        AppIconManager.sha256Hex(of: data)
    }
}
