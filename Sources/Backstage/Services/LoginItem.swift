import AppKit
import Observation
import Security
import ServiceManagement

struct LoginLocation: Equatable {
    let path: String
    let bundleID: String
    let team: String?
    let installed: Bool

    static func current() -> Self {
        let url = Bundle.main.bundleURL.resolvingSymlinksInPath()
        let directories = FileManager.default.urls(for: .applicationDirectory, in: [.userDomainMask, .localDomainMask])
        var code: SecStaticCode?
        var info: CFDictionary?
        if SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code {
            SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        }
        let team = (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
        return Self(path: url.path, bundleID: Bundle.main.bundleIdentifier ?? "확인 불가", team: team,
                    installed: directories.contains { $0.resolvingSymlinksInPath().path == url.deletingLastPathComponent().path })
    }

    var advice: String {
        if !installed { return "응용 프로그램 폴더 밖에서 실행 중입니다. 설치한 사본에서 다시 확인하세요." }
        if team == nil { return "개발 팀을 확인할 수 없는 빌드입니다. 배포용 서명본에서 다시 확인하세요." }
        return "로그인 항목 설정에서 Backstage를 확인한 뒤 상태를 다시 불러오세요."
    }
}

@MainActor @Observable final class LoginItem {
    typealias Status = SMAppService.Status
    private let allowInitialRegistration: Bool
    private let read: () -> Status
    private let update: (Bool) async throws -> Void
    private(set) var status: Status
    private(set) var pending = false
    private(set) var failure: String?

    init(allowInitialRegistration: Bool = false,
         read: @escaping () -> Status = { SMAppService.mainApp.status },
         update: @escaping (Bool) async throws -> Void = { enabled in
             if enabled { try SMAppService.mainApp.register() }
             else { try await SMAppService.mainApp.unregister() }
         }) {
        self.allowInitialRegistration = allowInitialRegistration
        self.read = read
        self.update = update
        self.status = read()
    }

    var registered: Bool { status == .enabled || status == .requiresApproval }
    var available: Bool { registered || status == .notRegistered || (status == .notFound && allowInitialRegistration) }

    func refresh() {
        guard !pending else { return }
        status = read()
        failure = nil
    }

    func set(_ enabled: Bool) async {
        guard !pending else { return }
        refresh()
        guard available, enabled != registered else { return }
        pending = true
        defer { status = read(); pending = false }
        do {
            try await update(enabled)
            if enabled && read() == .notFound {
                failure = "등록 요청 후 시스템이 항목을 찾지 못했습니다. 로그인 항목 설정을 확인하세요."
            }
        }
        catch { failure = error.localizedDescription }
    }
}

// Capture the open-application event before SwiftUI starts its window tasks.
// A manual launch must never replace the last observed login launch.
@MainActor final class LaunchObserver: NSObject, NSApplicationDelegate {
    static let key = "lastLoginLaunch"
    // Owned here so a login launch can start apps even when no window opens.
    let portal = Portal()

    @discardableResult
    static func record(_ event: NSAppleEventDescriptor?, in defaults: UserDefaults, at date: Date) -> Bool {
        guard let event, event.eventClass == kCoreEventClass, event.eventID == kAEOpenApplication,
              event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        else { return false }
        defaults.set(date.timeIntervalSince1970, forKey: key)
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Self.record(NSAppleEventManager.shared().currentAppleEvent, in: .standard, at: Date()) {
            portal.startLoginGroup()
        }
    }
}
