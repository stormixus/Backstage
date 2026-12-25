import Foundation

enum SuiteAction: String {
    case start = "실행", stop = "종료", restart = "재시작"
}

extension Entry {
    var canStop: Bool {
        guard !legacy, status == .running, pids.count == 1,
              let selected = installation?.url, let activeURL else { return false }
        return selected.standardizedFileURL.path == activeURL.standardizedFileURL.path
    }

    func exclusion(for action: SuiteAction) -> String? {
        if legacy { return "구버전 실행 중" }
        if pids.count > 1 { return "여러 사본 실행 중" }
        if status == .planned || status == .missing { return status.rawValue }
        if action == .start { return status == .running ? "이미 실행 중" : nil }
        if status != .running { return "실행 안 됨" }
        return canStop ? nil : "다른 사본 또는 경로 확인 불가"
    }
}

struct SuiteTarget {
    let entry: Entry
    let installation: Installation
    let launched: Date?
    let executableID: UInt64

    static func fileID(_ installation: Installation, product: Product) -> UInt64? {
        let path = installation.url.appending(path: "Contents/MacOS/\(product.id)")
        let parent = installation.url.deletingLastPathComponent().resolvingSymlinksInPath()
        let resolved = parent.appending(path: installation.url.lastPathComponent + "/Contents/MacOS/" + product.id)
        guard path.resolvingSymlinksInPath().path == resolved.path else { return nil }
        return (try? FileManager.default.attributesOfItem(atPath: path.path)[.systemFileNumber] as? NSNumber)?.uint64Value
    }
}

struct SuitePlan {
    let action: SuiteAction
    let title: String
    let targets: [SuiteTarget]
    let skipped: [String]

    init(action: SuiteAction, title: String, entries: [Entry], busy: Set<String>,
         capture: (Entry) -> SuiteTarget?) {
        self.action = action
        self.title = title
        var accepted: [SuiteTarget] = []
        var excluded: [String] = []
        var seen: Set<String> = []
        for entry in entries where seen.insert(entry.id).inserted {
            if let reason = busy.contains(entry.id) ? "처리 중" : entry.exclusion(for: action) {
                excluded.append("\(entry.id) · \(reason)")
            } else if let target = capture(entry) {
                accepted.append(target)
            } else { excluded.append("\(entry.id) · 상태 변경 또는 확인 불가") }
        }
        targets = accepted
        skipped = excluded
    }

    // Runs without a confirmation, so apps that are already running are left out
    // and anything still skipped is a problem the user should hear about.
    static func login(_ group: LaunchGroup, entries: [Entry], busy: Set<String>,
                      capture: (Entry) -> SuiteTarget?) -> Self {
        Self(action: .start, title: "\(group.name) · 로그인 시",
             entries: entries.filter { group.members.contains($0.id) && $0.status != .running },
             busy: busy, capture: capture)
    }

    func needsAlert(_ report: Report, attended: Bool) -> Bool {
        report.failed > 0 || !skipped.isEmpty || (attended && targets.count > 1)
    }

    var preview: String {
        let names = targets.map { target in
            let pid = target.entry.pids.first.map { " · PID \($0)" } ?? ""
            return target.entry.id + pid + "\n" + target.installation.url.path
        }
        var sections = [names.joined(separator: "\n")]
        if !skipped.isEmpty { sections.append("제외\n" + skipped.joined(separator: "\n")) }
        if action != .start { sections.append("작업을 먼저 저장하세요. 정상 종료를 거부한 앱은 그대로 둡니다.") }
        return sections.joined(separator: "\n\n")
    }

    struct Report {
        let text: String
        let failed: Int
        let cancelled: [String]
        let retryable: [String]
    }

    @MainActor func execute(shouldStop: () -> Bool = { false }, using perform: (SuiteTarget, SuiteAction) async throws -> Void) async -> Report {
        var finished: [String] = []
        var failed: [String] = []
        var cancelled: [String] = []
        var retryable: [String] = []
        for (index, target) in targets.enumerated() {
            if shouldStop() || Task.isCancelled {
                cancelled = targets[index...].map(\.entry.id)
                break
            }
            do {
                try await perform(target, action)
                finished.append(target.entry.id)
            } catch {
                if action == .start { retryable.append(target.entry.id) }
                failed.append("\(target.entry.id) · \(error.localizedDescription)")
            }
        }
        var lines = ["\(action.rawValue) 완료 \(finished.count)개 · 실패 \(failed.count)개 · 제외 \(skipped.count)개"]
        if !finished.isEmpty { lines.append(finished.joined(separator: ", ")) }
        if !failed.isEmpty { lines.append("실패\n" + failed.joined(separator: "\n")) }
        if !skipped.isEmpty { lines.append("제외\n" + skipped.joined(separator: "\n")) }
        if !cancelled.isEmpty {
            lines.append("취소 \(cancelled.count)개 · " + cancelled.joined(separator: ", "))
            if action == .start { retryable += cancelled }
        }
        return Report(text: lines.joined(separator: "\n\n"), failed: failed.count,
                      cancelled: cancelled, retryable: retryable)
    }
}
