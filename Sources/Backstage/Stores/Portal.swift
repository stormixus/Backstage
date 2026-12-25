import BackCore
import BackIPC
import Accessibility
import AppKit
import Combine
import Observation

@MainActor @Observable
final class Portal {
    var entries = Product.catalog.map { Entry(product: $0) }
    var busy: Set<String> = []
    var problem: String?
    var confirmation: SuitePlan?
    private(set) var groups = LaunchGroup.read(from: .standard)
    private(set) var loginGroupID = LaunchGroup.readLoginID(from: .standard)
    private(set) var progress: BatchProgress?
    private(set) var history: [ActivityRecord] = []

    func cancelRemaining() {
        guard progress?.canStop == true else { return }
        progress?.stopping = true
    }

    func clearHistory() { history.removeAll() }

    func retry(_ record: ActivityRecord) {
        guard !record.report.retryable.isEmpty else { return }
        request(.start, group: LaunchGroup(name: "미완료 앱", members: record.report.retryable))
    }
    private(set) var usage: [String: ProcessUsage] = [:]

    func saveGroups(_ groups: [LaunchGroup], to defaults: UserDefaults = .standard) throws {
        let clean = LaunchGroup.validated(groups)
        guard clean.count == groups.count else { throw CocoaError(.validationMissingMandatoryProperty) }
        defaults.set(try JSONEncoder().encode(clean), forKey: "BackstageLaunchGroups")
        self.groups = clean
    }

    var loginGroup: LaunchGroup? { groups.first { $0.id == loginGroupID } }

    func setLoginGroup(_ id: UUID?, in defaults: UserDefaults = .standard) {
        defaults.set(id?.uuidString, forKey: LaunchGroup.loginKey)
        loginGroupID = id
    }

    func startLoginGroup() {
        guard loginGroup != nil else { return }
        Task {
            await refresh()
            // Another scan may have replaced ours, and an open dialog belongs to the user.
            while !hasScanned || confirmation != nil || progress != nil || problem != nil {
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            }
            guard let group = loginGroup else { return }
            let plan = SuitePlan.login(group, entries: entries, busy: busy, capture: Lifecycle.capture)
            if !plan.targets.isEmpty { run(plan, attended: false) }
            else if !plan.skipped.isEmpty {
                problem = (["로그인 시 ‘\(group.name)’ 묶음을 실행하지 못했습니다."] + plan.skipped).joined(separator: "\n")
            }
        }
    }

    func sampleUsage() async {
        let targets = entries.reduce(into: [String: pid_t]()) { dict, entry in
            guard entry.pids.count == 1, let pid = entry.pids.first, !entry.legacy,
                  let process = NSRunningApplication(processIdentifier: pid), !process.isTerminated,
                  process.bundleIdentifier == entry.product.bundleID,
                  process.bundleURL?.path == entry.activeURL?.path else { return }
            dict[entry.id] = pid
        }
        let prior = usage
        let snapshot = await Task.detached(priority: .utility) {
            ProcessUsage.collect(targets, previous: prior)
        }.value
        if !Task.isCancelled {
            usage = snapshot.filter { id, value in
                entries.contains { $0.id == id && $0.pids == [value.sample.pid] }
            }
        }
    }

    private(set) var preferences = UserDefaults.standard.data(forKey: "BackstageSettings")
        .flatMap { try? Preferences.decode($0) } ?? Preferences()

    func apply(_ value: Preferences) throws {
        let data = try value.encoded()
        preferences = try Preferences.decode(data)
        UserDefaults.standard.set(data, forKey: "BackstageSettings")
        monitor = nil
        startMonitoring()
    }

    private var hasScanned = false

    private var monitor: AnyCancellable?
    private var scanID = 0

    func startMonitoring() {
        guard monitor == nil else { return }
        let center = NSWorkspace.shared.notificationCenter
        monitor = center.publisher(for: NSWorkspace.didLaunchApplicationNotification)
            .merge(with: center.publisher(for: NSWorkspace.didTerminateApplicationNotification))
            .map { _ in () }
            .merge(with: Timer.publish(every: TimeInterval(preferences.refreshSeconds), on: .main, in: .common).autoconnect().map { _ in () })
            .prepend(())
            .sink { [weak self] _ in Task { @MainActor in await self?.refresh() } }
    }

    func refresh() async {
        scanID += 1
        let current = scanID
        let installations = await Task.detached(priority: .utility) {
            Product.catalog.map(Discovery.scan)
        }.value
        guard current == scanID else { return }
        let updated = zip(Product.catalog, installations).map { product, installation in
            let apps = Lifecycle.running(product)
            let active = apps.first?.bundleURL ?? apps.first?.executableURL
            return Entry(product: product, installation: installation, pids: apps.map(\.processIdentifier),
                         activeURL: active, legacy: apps.contains { $0.bundleIdentifier != product.bundleID })
        }
        let changes = Entry.changes(from: hasScanned ? entries : nil, to: updated, excluding: busy)
        hasScanned = true
        if updated != entries { entries = updated }
        if preferences.announce, !changes.isEmpty, NSWorkspace.shared.isVoiceOverEnabled, NSApp?.isActive == true {
            AccessibilityNotification.Announcement(changes.joined(separator: ", ")).post()
        }
    }

    func request(_ action: SuiteAction, entry: Entry? = nil, group: LaunchGroup? = nil) {
        guard confirmation == nil, progress == nil, problem == nil else { return }
        let selected = entries.filter { item in
            if let entry { return item == entry }
            if let group { return group.members.contains(item.id) }
            return true
        }
        let title = entry?.id ?? group?.name ?? "전체 앱"
        let plan = SuitePlan(action: action, title: title, entries: selected, busy: busy, capture: Lifecycle.capture)
        if plan.targets.isEmpty {
            problem = (["\(action.rawValue)할 대상이 없습니다."] + plan.skipped).joined(separator: "\n")
        } else { confirmation = plan }
    }

    func run(_ plan: SuitePlan, attended: Bool = true) {
        confirmation = nil
        guard progress == nil else { return }
        let ids = Set(plan.targets.map { $0.entry.id })
        guard !ids.isEmpty, busy.isDisjoint(with: ids) else {
            problem = "이미 처리 중인 앱이 있습니다. 작업이 끝난 후 다시 시도하세요."
            return
        }
        busy.formUnion(ids)
        progress = BatchProgress(total: plan.targets.count)
        Task {
            defer { progress = nil; busy.subtract(ids) }
            // A request already submitted to macOS cannot be withdrawn.
            let report = await plan.execute(shouldStop: { progress?.stopping == true }) { target, action in
                progress?.current += 1
                progress?.item = "\(target.entry.id) \(action.rawValue) 중"
                try await Lifecycle.apply(target, action: action)
            }
            let record = ActivityRecord(title: "\(plan.title) · \(plan.action.rawValue)", report: report)
            history.insert(record, at: 0)
            history = Array(history.prefix(20))
            await refresh()
            if plan.needsAlert(report, attended: attended) {
                problem = report.text
            }
        }
    }

    func perform(_ entry: Entry) {
        guard !busy.contains(entry.id) else { return }
        guard entry.status == .ready, let target = Lifecycle.capture(entry) else {
            if entry.status == .running { request(.stop, entry: entry) }
            else if !busy.contains(entry.id) { problem = Lifecycle.Failure.changed.localizedDescription }
            return
        }
        guard busy.insert(entry.id).inserted else { return }
        Task {
            defer { busy.remove(entry.id) }
            do { try await Lifecycle.apply(target, action: .start) }
            catch { problem = "\(entry.id) · \(error.localizedDescription)" }
            await refresh()
        }
    }
}
