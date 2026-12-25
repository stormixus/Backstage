import AppKit

@MainActor
enum Lifecycle {
    enum Failure: LocalizedError {
        case changed, refused, timeout, launchTimeout
        var errorDescription: String? {
            switch self {
            case .changed: "앱 위치 또는 실행 상태가 바뀌었습니다. 새로고침 후 다시 시도하세요."
            case .refused: "앱이 종료 요청을 거부했습니다. 해당 앱을 확인하세요."
            case .launchTimeout: "실행 응답이 지연됩니다. 다시 시도하기 전에 실행 상태를 확인하세요."
            case .timeout: "아직 실행 중입니다. 해당 앱에서 종료 확인이 필요한지 확인하세요."
            }
        }
    }

    static func matches(_ product: Product, identifier: String?, url: URL?, executable: URL? = nil) -> Bool {
        guard let id = product.bundleID else { return false }
        if identifier == id { return true }
        guard product.id == "Clipback" else { return false }
        return url?.path.hasSuffix("/Clipback/Clipback.app") == true ||
            executable?.path.hasSuffix("/Clipback/Clipback.app/Contents/MacOS/Clipback") == true
    }

    static func running(_ product: Product) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            !$0.isTerminated && matches(product, identifier: $0.bundleIdentifier, url: $0.bundleURL, executable: $0.executableURL)
        }
    }

    static func capture(_ entry: Entry) -> SuiteTarget? {
        guard let install = entry.installation,
              Discovery.inspect(install.url, for: entry.product) == install,
              let fileID = SuiteTarget.fileID(install, product: entry.product) else { return nil }
        let apps = running(entry.product)
        if entry.pids.isEmpty {
            guard apps.isEmpty else { return nil }
            return SuiteTarget(entry: entry, installation: install, launched: nil, executableID: fileID)
        }
        guard entry.canStop, apps.count == 1, let app = apps.first,
              app.processIdentifier == entry.pids.first, let date = app.launchDate,
              matchesCopy(app, product: entry.product, url: install.url) else { return nil }
        return SuiteTarget(entry: entry, installation: install, launched: date, executableID: fileID)
    }

    private static func matchesCopy(_ app: NSRunningApplication, product: Product, url: URL) -> Bool {
        !app.isTerminated && app.bundleIdentifier == product.bundleID &&
        app.bundleURL?.standardizedFileURL.path == url.standardizedFileURL.path &&
        app.executableURL?.standardizedFileURL.path == url.appending(path: "Contents/MacOS/\(product.id)").standardizedFileURL.path
    }

    private static func validate(_ target: SuiteTarget) throws {
        let product = target.entry.product
        guard Discovery.inspect(target.installation.url, for: product) == target.installation,
              SuiteTarget.fileID(target.installation, product: product) == target.executableID else { throw Failure.changed }
        if Product.catalog.contains(product), Discovery.scan(product) != target.installation { throw Failure.changed }
    }

    @MainActor private final class LaunchRequest {
        var continuation: CheckedContinuation<NSRunningApplication, Error>?
        func finish(_ app: NSRunningApplication?, _ error: Error?) {
            guard let continuation else { return }
            self.continuation = nil
            if let app { continuation.resume(returning: app) }
            else { continuation.resume(throwing: error ?? Failure.changed) }
        }
    }

    static func launch(_ product: Product, at url: URL) async throws {
        guard running(product).isEmpty, Discovery.inspect(url, for: product) != nil else { throw Failure.changed }
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = false
        let request = LaunchRequest()
        let app = try await withCheckedThrowingContinuation { continuation in
            request.continuation = continuation
            NSWorkspace.shared.openApplication(at: url, configuration: config) { app, error in
                Task { @MainActor in request.finish(app, error) }
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(12))
                request.finish(nil, Failure.launchTimeout)
            }
        }
        guard matchesCopy(app, product: product, url: url) else { throw Failure.changed }
    }

    static func quit(_ product: Product, pid: pid_t) async throws {
        guard let app = running(product).first(where: { $0.processIdentifier == pid }),
              let url = app.bundleURL, let install = Discovery.inspect(url, for: product),
              let target = capture(Entry(product: product, installation: install, pids: [pid], activeURL: url))
        else { throw Failure.changed }
        try await quit(target)
    }

    private static func quit(_ target: SuiteTarget) async throws {
        try validate(target)
        let entry = target.entry
        let apps = running(entry.product)
        guard entry.canStop, apps.count == 1, let app = apps.first,
              app.processIdentifier == entry.pids.first,
              let launched = target.launched, launched == app.launchDate,
              matchesCopy(app, product: entry.product, url: target.installation.url)
        else { throw Failure.changed }
        guard app.terminate() else { throw Failure.refused }
        for _ in 0..<50 {
            if app.isTerminated { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        if !app.isTerminated { throw Failure.timeout }
    }

    static func apply(_ target: SuiteTarget, action: SuiteAction) async throws {
        try await sequence(action, stop: { try await quit(target) }, start: {
            try validate(target)
            try await launch(target.entry.product, at: target.installation.url)
        })
    }

    static func sequence(_ action: SuiteAction, stop: () async throws -> Void,
                         start: () async throws -> Void) async throws {
        if action != .start { try await stop() }
        guard action != .stop else { return }
        try Task.checkCancellation()
        do { try await start() }
        catch {
            if action == .restart { throw RestartFailure(reason: error.localizedDescription) }
            throw error
        }
    }

    struct RestartFailure: LocalizedError {
        let reason: String
        var errorDescription: String? { "종료 후 다시 실행하지 못했습니다. " + reason }
    }
}
