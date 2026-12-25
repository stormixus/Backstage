import Foundation
import BackCore
import Testing
@testable import Backstage

struct PortalBackupTests {
    @Test func compatibilityAndRoundTrip() throws {
        let old = try PortalBackup.decode(Preferences().encoded())
        #expect(old.groups == nil)
        let group = LaunchGroup(name: "캡처: \"업무\"", members: ["Clipback","Snapback"])
        let current = PortalBackup(settings: Preferences(), groups: [group])
        #expect(try PortalBackup.decode(current.encoded()) == current)
        let empty = PortalBackup(settings: Preferences(), groups: [])
        #expect(try PortalBackup.decode(empty.encoded()).groups == [])
    }

    @Test func malformedGroupsAndDuplicateKeys() throws {
        let group = LaunchGroup(name: "a", members: ["Clipback"])
        for items in [[group,group], [LaunchGroup(name:"x", members:["other"])],
                      [LaunchGroup(name:"y", members:["Clipback","Clipback"])]] {
            #expect(throws: Error.self) { try PortalBackup(settings: Preferences(), groups: items).encoded() }
        }
        let data = try PortalBackup(settings: Preferences(), groups: [group]).encoded()
        let bad = Data("{\"format\":\"Backstage/2\",".utf8) + data.dropFirst()
        #expect(throws: Error.self) { try PortalBackup.decode(bad) }
        #expect(throws: Error.self) { try PortalBackup.decode(Data(repeating: 32, count: PortalBackup.limit+1)) }
    }
}
