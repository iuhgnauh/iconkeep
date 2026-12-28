import Foundation
import IconKeepCore

enum CLIFormatters {
    static func printJSON(_ value: AnyCodable) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(value),
           let str = String(data: data, encoding: .utf8) {
            print(str)
        }
    }

    static func printHuman(method: String, result: AnyCodable) {
        guard let dict = result.dictionaryValue else {
            printJSON(result)
            return
        }

        switch method {
        case "status":
            let managed = dict["managedIcons"]?.intValue ?? 0
            let healthy = dict["healthyIcons"]?.intValue ?? 0
            let broken = dict["brokenIcons"]?.intValue ?? 0
            let missing = dict["missingApps"]?.intValue ?? 0
            let autoHeal = dict["autoHeal"]?.boolValue ?? true
            print("IconKeep \(dict["version"]?.stringValue ?? AppIdentity.version)")
            print("Managed icons: \(managed) (healthy: \(healthy), needs repair: \(broken), missing apps: \(missing))")
            print("Auto-heal on launch: \(autoHeal ? "on" : "off")")

        case "icon.verify":
            let icons = dict["icons"]?.arrayValue ?? []
            if icons.isEmpty {
                print("No managed custom icons.")
                return
            }
            for item in icons {
                guard let d = item.dictionaryValue else { continue }
                let path = d["appPath"]?.stringValue ?? ""
                let exists = d["appExists"]?.boolValue ?? false
                let healthy = d["isHealthy"]?.boolValue ?? false
                let label = !exists ? "missing" : (healthy ? "healthy" : "needs-repair")
                print("[\(label)] \(path)")
            }

        case "icon.heal":
            let checked = dict["checked"]?.intValue ?? 0
            let repaired = dict["repaired"]?.arrayValue?.compactMap(\.stringValue) ?? []
            let missing = dict["missingApps"]?.arrayValue?.compactMap(\.stringValue) ?? []
            let failed = dict["failed"]?.arrayValue?.compactMap(\.stringValue) ?? []
            print("Checked \(checked) managed icon(s): repaired \(repaired.count), missing apps \(missing.count), failed \(failed.count).")

        case "icon.set":
            print("Applied custom icon to \(dict["app"]?.stringValue ?? "")")

        case "icon.restore":
            print("Restored original icon for \(dict["app"]?.stringValue ?? "")")

        case "icon.export":
            let count = dict["exported"]?.intValue ?? 0
            let dest = dict["destination"]?.stringValue ?? ""
            print("Exported \(count) custom icon(s) to \(dest)")

        case "icon.import":
            let applied = dict["applied"]?.arrayValue?.count ?? 0
            let missing = dict["missingApps"]?.arrayValue?.count ?? 0
            let failed = dict["failed"]?.arrayValue?.count ?? 0
            print("Imported backup: applied \(applied), missing apps \(missing), failed \(failed).")

        case "reset":
            let restored = dict["restoredAppIcons"]?.arrayValue?.count ?? 0
            let failures = dict["failures"]?.arrayValue?.compactMap(\.stringValue) ?? []
            print("Restored \(restored) custom app icon(s).")
            if !failures.isEmpty {
                for f in failures {
                    print("Failure: \(f)")
                }
            }

        default:
            printJSON(result)
        }
    }
}
