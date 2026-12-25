import AppKit
import Testing
import ServiceManagement
@testable import Backstage

@MainActor struct LoginItemTests {
    @MainActor final class Stub {
        var state: SMAppService.Status = .notFound
        var requests: [Bool] = []
        var fail = false
        func update(_ value: Bool) async throws {
            requests.append(value)
            if fail { throw CocoaError(.fileWriteNoPermission) }
            state = value ? .requiresApproval : .notRegistered
        }
    }

    @Test func unavailableAndExternalChanges() async {
        let stub = Stub()
        let item = LoginItem(read: { stub.state }, update: stub.update)
        #expect(!item.available)
        await item.set(true)
        #expect(stub.requests.isEmpty)
        stub.state = .notRegistered
        item.refresh()
        #expect(item.available && !item.registered)
        await item.set(true)
        #expect(item.registered && item.status == .requiresApproval)
        stub.state = .enabled
        item.refresh()
        await item.set(true)
        #expect(stub.requests == [true])
        await item.set(false)
        #expect(!item.registered && stub.requests == [true, false])
    }

    @Test func missingSignedItemAllowsOneExplicitAttempt() async {
        let stub = Stub()
        let item = LoginItem(allowInitialRegistration: true, read: { stub.state }, update: stub.update)
        #expect(item.available && !item.registered && stub.requests.isEmpty)
        await item.set(true)
        await item.set(true)
        #expect(item.status == .requiresApproval && stub.requests == [true])
    }

    @Test func refusalPreservesSystemState() async {
        let stub = Stub()
        stub.state = .enabled
        stub.fail = true
        let item = LoginItem(read: { stub.state }, update: stub.update)
        await item.set(false)
        #expect(item.failure != nil && item.registered && !item.pending)
        stub.state = .notFound
        await item.set(false)
        #expect(stub.requests.count == 1 && !item.available)
    }

    @Test func onlyLoginLaunchUpdatesTimestamp() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let event = NSAppleEventDescriptor(eventClass: kCoreEventClass, eventID: kAEOpenApplication,
                                           targetDescriptor: nil, returnID: -1, transactionID: 0)
        let date = Date(timeIntervalSince1970: 12345)
        LaunchObserver.record(event, in: defaults, at: date)
        #expect(defaults.object(forKey: LaunchObserver.key) == nil)
        event.setParam(NSAppleEventDescriptor(enumCode: keyAELaunchedAsLogInItem), forKeyword: keyAEPropData)
        LaunchObserver.record(event, in: defaults, at: date)
        LaunchObserver.record(nil, in: defaults, at: Date())
        #expect(defaults.double(forKey: LaunchObserver.key) == 12345)
    }

    @Test func locationGuidance() {
        let a = LoginLocation(path: "/tmp/app", bundleID: "test", team: nil, installed: false)
        let b = LoginLocation(path: "/Applications/app", bundleID: "test", team: nil, installed: true)
        #expect(a.advice != b.advice)
        #expect(!LoginLocation.current().path.isEmpty)
    }
}
