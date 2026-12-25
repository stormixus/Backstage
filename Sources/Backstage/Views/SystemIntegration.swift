import Accessibility
import SwiftUI
import ServiceManagement

enum PermissionGuide {
    case accessibility, recording

    static func guide(for product: Product) -> (Self, String)? {
        switch product.id {
        case "Clipback": (.accessibility, "다른 앱에 자동으로 붙여넣을 때 필요합니다. 수동 복사는 권한 없이 사용할 수 있습니다.")
        case "Snapback": (.recording, "화면 캡처와 녹화에 필요합니다. 이미지 파일 편집은 권한 없이 사용할 수 있습니다.")
        case "Folderback": (.accessibility, "Finder 창과 다른 앱의 열기 및 저장 대화상자를 제어할 때 필요합니다.")
        case "Tuckback": (.accessibility, "메뉴 막대 항목을 읽을 때 필요합니다. 화면 녹화 권한은 필요하지 않습니다.")
        default: nil
        }
    }

    var title: String { self == .recording ? "화면 및 시스템 오디오 녹화" : "손쉬운 사용" }
    var url: URL {
        let pane = self == .recording ? "ScreenCapture" : "Accessibility"
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)")!
    }
}

struct PermissionCard: View {
    let product: Product
    @State private var failed = false
    var body: some View {
        if let (guide, reason) = PermissionGuide.guide(for: product) {
            VStack(alignment: .leading, spacing: 10) {
                Label(guide.title, systemImage: "hand.raised").font(.headline)
                Text(reason)
                Text("시스템 설정의 개인정보 보호 및 보안에서 \(product.id)의 허용 여부를 직접 확인하세요.")
                    .foregroundStyle(.secondary)
                Button("시스템 설정 열기", systemImage: "arrow.up.forward.square") {
                    failed = !NSWorkspace.shared.open(guide.url)
                }
                if failed { Text("설정을 열 수 없습니다. 해당 항목으로 직접 이동하세요.").foregroundStyle(.red) }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(20).panel()
        }
    }
}

struct LoginSettings: View {
    @AppStorage(LaunchObserver.key) private var lastLogin = 0.0
    @State private var item: LoginItem
    init() {
        let copy = LoginLocation.current()
        _item = State(initialValue: LoginItem(allowInitialRegistration: copy.installed && copy.team != nil))
    }
    @State private var location = LoginLocation.current()

    static func description(_ status: SMAppService.Status) -> String {
        switch status {
        case .notRegistered: "등록되지 않음"
        case .enabled: "로그인 시 실행 등록됨"
        case .requiresApproval: "시스템 설정에서 승인 필요"
        case .notFound: "시스템이 로그인 항목을 찾지 못했습니다."
        @unknown default: "상태를 확인할 수 없습니다."
        }
    }

    var body: some View {
        Section("로그인 항목") {
            if item.available {
                Toggle("로그인 시 Backstage 실행", isOn: Binding(get: {
                    item.registered
                }, set: { value in Task { await item.set(value) } })).disabled(item.pending)
            }
            LabeledContent("시스템 상태", value: Self.description(item.status))
            LabeledContent("마지막 로그인 자동 실행", value: lastLogin > 0
                ? Date(timeIntervalSince1970: lastLogin).formatted(date: .abbreviated, time: .standard)
                : "아직 확인되지 않음")
            if item.status == .notFound && item.available {
                Text("스위치를 켜면 현재 설치된 Backstage로 등록을 시도합니다.")
            } else if item.status == .requiresApproval {
                Text("시스템 설정에서 Backstage를 허용해야 로그인 시 실행됩니다.")
            } else if !item.available {
                Label(location.advice, systemImage: "exclamationmark.triangle")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            if let failure = item.failure { Text(failure).foregroundStyle(.red) }
            HStack {
                Button("상태 재확인") {
                    location = .current()
                    item.refresh()
                    if NSWorkspace.shared.isVoiceOverEnabled {
                        AccessibilityNotification.Announcement(Self.description(item.status)).post()
                    }
                }.disabled(item.pending)
                Button("로그인 항목 설정 열기") { SMAppService.openSystemSettingsLoginItems() }
            }
            DisclosureGroup("실행 중인 사본 정보") {
                Text(location.path).textSelection(.enabled)
                LabeledContent("번들 ID", value: location.bundleID)
                LabeledContent("서명 팀", value: location.team ?? "확인되지 않음")
            }
            Text("Backstage만 등록합니다. 개별 앱의 로그인 설정은 유지됩니다.").foregroundStyle(.secondary)
        }
        .onAppear { item.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            item.refresh()
        }
    }
}

struct SuiteMenu: View {
    let portal: Portal
    @Environment(\.openWindow) private var openWindow
    func show() {
        openWindow(id: "portal")
        NSApp.activate(ignoringOtherApps: true)
    }

    var body: some View {
        Button("Backstage 열기", action: show)
        Button("전체 실행…") { show(); portal.request(.start) }
            .disabled(portal.progress != nil || !portal.entries.contains { $0.status == .ready })
        Button("전체 종료…") { show(); portal.request(.stop) }
            .disabled(portal.progress != nil || !portal.entries.contains(where: \.canStop))
        if !portal.groups.isEmpty {
            Menu("앱 묶음") {
                ForEach(portal.groups) { group in
                    Button(group.name + " 실행…") { show(); portal.request(.start, group: group) }
                }
            }.disabled(portal.progress != nil)
        }
        if let progress = portal.progress {
            Text(progress.title)
            Button("남은 작업 취소") { portal.cancelRemaining() }.disabled(!progress.canStop)
        }
        Divider()
        ForEach(portal.entries) { entry in
            let busy = portal.busy.contains(entry.id)
            let action = entry.status == .running ? "종료…" : "실행"
            let allowed = entry.canStop || entry.status == .ready
            Button {
                if entry.status == .running {
                    show()
                    portal.request(.stop, entry: entry)
                } else { portal.perform(entry) }
            } label: {
                Text("\(entry.id) · \(busy ? "처리 중" : entry.status.rawValue)\(allowed && !busy ? " · " + action : "")")
            }.disabled(!allowed || busy)
        }
        if portal.problem != nil { Button("작업 결과 확인…", action: show) }
        Divider()
        Button("새로고침") { Task { await portal.refresh() } }
        SettingsLink { Text("설정…") }
        Button("Backstage 종료") { NSApp.terminate(nil) }
    }
}
