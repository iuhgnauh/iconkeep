import Foundation
import IconKeepCore

extension IconApplierError {
    var localizedMessage: String {
        switch self {
        case .invalidAppBundle(let path):
            return String(format: L("icons.error.invalidBundle"), path)
        case .systemProtectedApp(let path):
            return String(format: L("icons.error.sipProtected"), path)
        case .permissionDenied(let path):
            return String(format: L("icons.error.permissionDenied"), path)
        case .invalidImageFile(let path):
            return String(format: L("icons.error.invalidImage"), path)
        case .missingExternalIcon(let path):
            return String(format: L("icons.error.missingExternal"), path)
        case .failedToApply(let path):
            return String(format: L("icons.error.failedToApply"), path)
        }
    }
}
