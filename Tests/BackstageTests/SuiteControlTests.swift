import AppKit
import Testing
@testable import Backstage

@MainActor
struct SuiteControlTests {
    private func sample(_ index: Int, pid: Int32? = nil) -> Entry {
        let product = Product.catalog[index]
        let url = URL(fileURLWithPath: "/Fixtures/\(product.id).app")
        return Entry(product: product, installation: Installation(url: url, version: "1", build: "1"),
                     pids: pid.map { [$0] } ?? [], activeURL: pid == nil ? nil : url)
    }

    private func fake(_ entry: Entry) -> SuiteTarget? {
        guard let install = entry.installation else { return nil }
        return SuiteTarget(entry: entry, installation: install, launched: nil, executableID: 0)
    }

    @Test func safeTargets() {
        var old = sample(0, pid: 1)
        old.legacy = true
        var different = sample(1, pid: 2)
        different.activeURL = URL(fileURLWithPath: "/Other/Snapback.app")
        var duplicates = sample(2, pid: 3)
        duplicates.pids.append(4)
        let eligible = sample(3, pid: 5)
        let plan = SuitePlan(action: .stop, title: "test", entries: [old, different, duplicates, eligible, eligible],
                             busy: [], capture: fake)
        #expect(plan.targets.map(\.entry.id) == ["Tuckback"])
        #expect(plan.skipped.count == 3)
        #expect(plan.preview.contains("PID 5"))
        #expect(plan.preview.contains("/Fixtures/Tuckback.app"))
        #expect(!old.canStop && !different.canStop && !duplicates.canStop)
        let launch = SuitePlan(action: .start, title: "test", entries: [
            sample(0), sample(1), Entry(product: Product.catalog[2]), eligible, Entry(product: Product.catalog[4])
        ], busy: ["Snapback"], capture: fake)
        #expect(launch.targets.map(\.entry.id) == ["Clipback"])
        #expect(launch.skipped.count == 4)
    }

    @Test func failureDoesNotStopBatch() async {
        let plan = SuitePlan(action: .stop, title: "test", entries: [sample(0, pid: 1), sample(1, pid: 2), sample(2, pid: 3)],
                             busy: [], capture: fake)
        var attempts: [String] = []
        let report = await plan.execute { target, _ in
            attempts.append(target.entry.id)
            if attempts.count == 1 { throw Lifecycle.Failure.refused }
            if attempts.count == 2 { throw Lifecycle.Failure.timeout }
        }
        #expect(attempts == ["Clipback", "Snapback", "Folderback"])
        #expect(report.failed == 2)
        #expect(report.text.contains("완료 1개"))
        #expect(report.text.contains("거부"))
        #expect(report.text.contains("아직 실행 중"))
    }

    @Test func restartRequiresExit() async throws {
        for failure in [Lifecycle.Failure.timeout, .refused, .changed] {
            do {
                try await Lifecycle.sequence(.restart, stop: { throw failure }, start: { Issue.record("unexpected launch") })
                Issue.record("expected failure")
            } catch { #expect(error as? Lifecycle.Failure == failure) }
        }
        var calls: [String] = []
        try await Lifecycle.sequence(.restart, stop: { calls.append("stop") }, start: { calls.append("start") })
        #expect(calls == ["stop", "start"])
    }

    @Test func resourceDeltas() {
        let first = UsageSample(pid: 1, started: 3, timestamp: 100, cpu: 5, bytes: 20)
        let next = UsageSample(pid: 1, started: 3, timestamp: 200, cpu: 155, bytes: 25)
        let reused = UsageSample(pid: 1, started: 4, timestamp: 220, cpu: 160, bytes: 10)
        #expect(first.percentage(since: nil) == nil)
        #expect(next.percentage(since: first) == 150)
        #expect(next.percentage(since: next) == nil)
        #expect(reused.percentage(since: first) == nil)
        let values = ProcessUsage.collect(["fixture": 1], previous: [:]) { _ in first }
        #expect(ProcessUsage.collect(["fixture": 1], previous: values) { _ in nil }.isEmpty)
        #expect(ProcessUsage.collect(["fixture": 2], previous: values) { _ in next }.isEmpty)
        let current = UsageSample.read(getpid())
        #expect(current?.pid == getpid())
        #expect((current?.bytes ?? 0) > 0)
    }

    @Test func storedGroups() throws {
        let suite = "Backstage.tests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let portal = Portal()
        let group = LaunchGroup(name: "  작업  ", members: ["Snapback", "Clipback", "Clipback", "Notchback", "unknown"])
        try portal.saveGroups([group], to: defaults)
        let saved = LaunchGroup.read(from: defaults)
        #expect(saved.first?.members == ["Clipback", "Snapback"])
        #expect(saved.first?.name == "작업")
        #expect(throws: Error.self) { try portal.saveGroups([group, group], to: defaults) }
        #expect(LaunchGroup.read(from: defaults) == saved)
        try portal.saveGroups([], to: defaults)
        #expect(LaunchGroup.read(from: defaults).isEmpty)
    }
}

extension SuiteControlTests {
    @Test func isolatedRestartAndStaleConfirmation() async throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.resolvingSymlinksInPath().appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: temp) }
        let product = Product(id: "RestartFixture", bundleID: "local.backstage.restart." + UUID().uuidString,
                              category: "", summary: "")
        let app = temp.appending(path: "RestartFixture.app")
        let macos = app.appending(path: "Contents/MacOS")
        try fm.createDirectory(at: macos, withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundlePackageType":"APPL", "CFBundleExecutable": product.id,
                                    "CFBundleIdentifier": product.bundleID!, "LSUIElement": true, "CFBundleVersion":"1"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: app.appending(path: "Contents/Info.plist"))
        let source = temp.appending(path: "main.swift")
        try """
        import AppKit
        let app = NSApplication.shared
        DispatchQueue.main.asyncAfter(deadline: .now()+15) { app.terminate(nil) }
        app.run()
        """.write(to: source, atomically: true, encoding: .utf8)
        let compiler = Process()
        compiler.executableURL = URL(fileURLWithPath: "/usr/bin/swiftc")
        compiler.arguments = [source.path, "-o", macos.appending(path: product.id).path]
        try compiler.run()
        compiler.waitUntilExit()
        try #require(compiler.terminationStatus == 0)
        let install = try #require(Discovery.inspect(app, for: product))
        let entry = Entry(product: product, installation: install)
        let launch = try #require(Lifecycle.capture(entry))
        try await Lifecycle.apply(launch, action: .start)
        let first = try #require(Lifecycle.running(product).first)
        let running = Entry(product: product, installation: install, pids: [first.processIdentifier], activeURL: app)
        let target = try #require(Lifecycle.capture(running))
        let wrong = SuiteTarget(entry: running, installation: install, launched: .distantPast,
                                executableID: target.executableID)
        do {
            try await Lifecycle.apply(wrong, action: .stop)
            Issue.record("Accepted an unrelated launch date")
        } catch Lifecycle.Failure.changed {}
        #expect(!first.isTerminated)
        try await Lifecycle.apply(target, action: .restart)
        #expect(first.isTerminated)
        let second = try #require(Lifecycle.running(product).first)
        #expect(first.processIdentifier != second.processIdentifier)
        do {
            try await Lifecycle.apply(target, action: .stop)
            Issue.record("Accepted a stale confirmation")
        } catch Lifecycle.Failure.changed {}
        #expect(!second.isTerminated)
        try await Lifecycle.quit(product, pid: second.processIdentifier)
        #expect(second.isTerminated)
    }
}

extension SuiteControlTests {
    @Test func cancellationLeavesSubmittedRequestAlone() async {
        let plan = SuitePlan(action: .start, title: "시험", entries: [sample(0),sample(1),sample(2),sample(3)],
                             busy: [], capture: fake)
        var calls: [String] = []
        var stop = false
        let result = await plan.execute(shouldStop: { stop }) { target, _ in
            calls.append(target.entry.id)
            if calls.count == 1 { throw Lifecycle.Failure.launchTimeout }
            stop = true
            await Task.yield()
        }
        #expect(calls == ["Clipback","Snapback"])
        #expect(result.failed == 1)
        #expect(result.cancelled == ["Folderback","Tuckback"])
        #expect(result.retryable == ["Clipback","Folderback","Tuckback"])
        #expect(result.text.contains("완료 1개"))
    }

    @Test func cancellationNeverRetriesTermination() async {
        let plan = SuitePlan(action: .stop, title: "시험", entries: [sample(0,pid: 1),sample(1,pid: 2)],
                             busy: [], capture: fake)
        let result = await plan.execute(shouldStop: { true }) { _, _ in Issue.record("cancelled before start") }
        #expect(result.cancelled.count == 2)
        #expect(result.retryable.isEmpty)
        #expect(result.failed == 0)
        var progress = BatchProgress(total: 2, current: 1)
        #expect(progress.canStop)
        progress.stopping = true
        #expect(!progress.canStop)
        #expect(!BatchProgress(total: 2, current: 2).canStop)
    }
}
