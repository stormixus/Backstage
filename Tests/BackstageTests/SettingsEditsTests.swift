import Testing
import BackCore
@testable import Backstage

struct SettingsEditsTests {
    @Test func importReadsOnlyShortcut() {
        let combo = ShortcutImport.clipback { key, domain in
            #expect(key == "combo")
            #expect(domain == "com.clipback.local.mac")
            return "⌘⌥V"
        }
        #expect(combo == "⌥⌘V")
        #expect(ShortcutImport.clipback { _, _ in nil } == nil)
        #expect(ShortcutImport.clipback { _, _ in "wrong" } == nil)
    }

    @Test func laterChangesBlockUndo() {
        let group = LaunchGroup(name: "작업", members: ["Clipback"])
        let snapshot = PortalBackup(settings: Preferences(), groups: [group])
        let point = RestorePoint(before: snapshot, applied: snapshot)
        #expect(point.isCurrent(settings: Preferences(), groups: [group]))
        #expect(!point.isCurrent(settings: Preferences(), groups: []))
        var changed = Preferences()
        changed.announce.toggle()
        #expect(!point.isCurrent(settings: changed, groups: [group]))
        let old = RestorePoint(before: snapshot, applied: PortalBackup(settings: Preferences(), groups: nil))
        #expect(old.isCurrent(settings: Preferences(), groups: []))
    }
}
