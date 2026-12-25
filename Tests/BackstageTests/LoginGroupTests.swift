import AppKit
import Testing
@testable import Backstage

@MainActor struct LoginGroupTests {
    private func entry(_ id: String, installed: Bool = true, pid: Int32? = nil) throws -> Entry {
        let product = try #require(Product.catalog.first { $0.id == id })
        let url = URL(fileURLWithPath: "/Fixtures/\(id).app")
        return Entry(product: product, installation: installed ? Installation(url: url, version: "1", build: "1") : nil,
                     pids: pid.map { [$0] } ?? [], activeURL: pid == nil ? nil : url)
    }

    private func fake(_ entry: Entry) -> SuiteTarget? {
        entry.installation.map { SuiteTarget(entry: entry, installation: $0, launched: nil, executableID: 0) }
    }

    @Test func runningMembersAreNotProblems() async throws {
        let group = LaunchGroup(name: "업무", members: ["Clipback", "Snapback", "Folderback"])
        let entries = try [entry("Clipback"), entry("Snapback", pid: 7), entry("Folderback"), entry("Tuckback")]
        let plan = SuitePlan.login(group, entries: entries, busy: [], capture: fake)
        #expect(plan.action == .start)
        #expect(plan.targets.map(\.entry.id) == ["Clipback", "Folderback"])
        #expect(plan.skipped.isEmpty)
        let success = await plan.execute { _, _ in }
        #expect(!plan.needsAlert(success, attended: false))
        #expect(plan.needsAlert(success, attended: true))
        let failure = await plan.execute { _, _ in throw Lifecycle.Failure.launchTimeout }
        #expect(plan.needsAlert(failure, attended: false))
    }

    @Test func missingMemberIsReported() async throws {
        let group = LaunchGroup(name: "업무", members: ["Clipback", "Snapback"])
        let entries = try [entry("Clipback"), entry("Snapback", installed: false)]
        let plan = SuitePlan.login(group, entries: entries, busy: [], capture: fake)
        #expect(plan.targets.map(\.entry.id) == ["Clipback"])
        #expect(plan.skipped.count == 1)
        let report = await plan.execute { _, _ in }
        #expect(plan.needsAlert(report, attended: false))
    }

    @Test func choiceIsStoredSeparately() throws {
        let suite = "Backstage.tests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let portal = Portal()
        let group = LaunchGroup(name: "업무", members: ["Clipback"])
        #expect(LaunchGroup.readLoginID(from: defaults) == nil)
        try portal.saveGroups([group], to: defaults)
        portal.setLoginGroup(group.id, in: defaults)
        #expect(LaunchGroup.readLoginID(from: defaults) == group.id)
        #expect(portal.loginGroup == group)
        try portal.saveGroups([], to: defaults)
        #expect(portal.loginGroup == nil)
        portal.setLoginGroup(nil, in: defaults)
        #expect(LaunchGroup.readLoginID(from: defaults) == nil)
    }

    @Test func onlyLoginLaunchTriggers() throws {
        let suite = "Backstage.tests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let event = NSAppleEventDescriptor(eventClass: kCoreEventClass, eventID: kAEOpenApplication,
                                           targetDescriptor: nil, returnID: -1, transactionID: 0)
        #expect(!LaunchObserver.record(event, in: defaults, at: Date()))
        #expect(!LaunchObserver.record(nil, in: defaults, at: Date()))
        event.setParam(NSAppleEventDescriptor(enumCode: keyAELaunchedAsLogInItem), forKeyword: keyAEPropData)
        #expect(LaunchObserver.record(event, in: defaults, at: Date()))
    }

    @Test func searchCoversDescription() throws {
        let snap = try entry("Snapback")
        #expect(snap.matches(""))
        #expect(snap.matches("  "))
        #expect(snap.matches("snap"))
        #expect(snap.matches("ocr"))
        #expect(snap.matches("텍스트"))
        #expect(snap.matches("캡처 텍스트"))
        #expect(!snap.matches("캡처 폴더"))
    }
}
