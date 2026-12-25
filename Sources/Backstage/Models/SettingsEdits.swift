import Foundation
import BackCore

struct RestorePoint {
    let before: PortalBackup
    let applied: PortalBackup

    func isCurrent(settings: Preferences, groups: [LaunchGroup]) -> Bool {
        applied.settings == settings && (applied.groups == nil || applied.groups == groups)
    }
}

enum ShortcutImport {
    static func clipback(read: (String, String) -> String? = { key, domain in
        CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? String
    }) -> String? {
        guard let domain = Product.catalog.first(where: { $0.id == "Clipback" })?.bundleID,
              let value = read("combo", domain) else { return nil }
        return try? Preferences.normalized(value)
    }
}
