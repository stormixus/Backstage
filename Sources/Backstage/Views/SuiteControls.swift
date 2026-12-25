import SwiftUI
import BackUI

struct SuiteButtons: View {
    @Environment(Portal.self) var portal
    var body: some View {
        HStack(spacing: 8) {
            Button("전체 실행…", systemImage: "play") { portal.request(.start) }
                .disabled(!portal.entries.contains { $0.status == .ready })
            Button("전체 종료…", systemImage: "stop") { portal.request(.stop) }
                .disabled(!portal.entries.contains(where: \.canStop))
        }.disabled(portal.progress != nil)
    }
}

struct ResourceLabel: View {
    let entry: Entry
    var compact = false
    @Environment(Portal.self) var portal

    var body: some View {
        if entry.status == .running {
            let reading = portal.usage[entry.id]
            let valid = !entry.legacy && entry.pids.count == 1 && reading?.sample.pid == entry.pids.first
            let cpu = valid ? reading?.percentage.map { String(format: "%.1f%%", $0) } ?? "측정 중" : "—"
            let memory = valid ? reading.map { ByteCountFormatter.string(fromByteCount: Int64(clamping: $0.sample.bytes), countStyle: .memory) } ?? "—" : "—"
            if compact {
                VStack(alignment: .trailing, spacing: 3) {
                    Text("CPU \(cpu)")
                    Text(memory)
                }.monospacedDigit().font(.caption).foregroundStyle(.secondary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(entry.id) CPU \(cpu), 메모리 \(memory)")
                    .help("메인 프로세스 기준 · CPU 한 코어 = 100% · 물리 메모리 사용량")
            } else {
                LabeledContent("CPU", value: cpu).monospacedDigit()
                LabeledContent("메모리", value: memory).monospacedDigit()
                Text("메인 프로세스의 물리 메모리와 CPU를 약 2초마다 측정합니다. 한 코어 사용률은 100%이며 측정할 수 없을 때는 —로 표시합니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct LaunchGroupsView: View {
    @Environment(Portal.self) var portal
    @State private var name = ""
    @State private var selected: Set<String> = []
    @State private var removing: LaunchGroup?
    @State private var editing: UUID?
    @State private var error: String?
    @State private var loginItem = LoginItem()
    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var duplicate: Bool {
        portal.groups.contains { $0.id != editing && $0.name.lowercased() == trimmed.lowercased() }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("앱 묶음").font(.largeTitle.bold())
            Text("함께 사용할 앱을 저장해 한 번에 실행하세요. 이미 실행 중인 앱은 건너뜁니다.").foregroundStyle(.secondary)
            if let group = portal.loginGroup, loginItem.status != .enabled {
                HStack {
                    Label("‘\(group.name)’ 묶음을 자동 실행하려면 설정에서 ‘로그인 시 Backstage 실행’을 켜고 시스템 승인을 확인하세요.",
                          systemImage: "exclamationmark.triangle")
                    Spacer()
                    SettingsLink { Text("설정 열기…") }
                }.padding(16).panel()
            }
            ForEach(portal.groups) { group in
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(group.name).font(.headline)
                        Text(group.members.joined(separator: " · ")).foregroundStyle(.secondary)
                        if portal.loginGroupID == group.id {
                            Label("로그인 시 자동 실행", systemImage: "power").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("실행…") { portal.request(.start, group: group) }
                        .disabled(portal.progress != nil)
                        .accessibilityLabel("\(group.name) 실행")
                    Menu {
                        Toggle("로그인 시 자동 실행", isOn: Binding(
                            get: { portal.loginGroupID == group.id },
                            set: { portal.setLoginGroup($0 ? group.id : nil) }
                        ))
                        Button("실행 중인 묶음 앱 종료…") { portal.request(.stop, group: group) }
                            .disabled(portal.progress != nil || !portal.entries.contains { group.members.contains($0.id) && $0.canStop })
                        Button("편집") { editing = group.id; name = group.name; selected = Set(group.members) }
                        Button("묶음 삭제…", role: .destructive) { removing = group }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("\(group.name) 관리")
                }.padding(16).panel()
            }
            VStack(alignment: .leading, spacing: 12) {
                Text(editing == nil ? "새 묶음" : "묶음 편집").font(.headline)
                TextField("묶음 이름", text: $name).textFieldStyle(.roundedBorder)
                ForEach(portal.entries.filter { $0.status != .planned }) { entry in
                    Toggle(isOn: Binding(get: { selected.contains(entry.id) }, set: { value in
                        if value { selected.insert(entry.id) } else { selected.remove(entry.id) }
                    })) {
                        HStack {
                            AppIcon(entry: entry, size: 24)
                            Text(entry.id)
                            Spacer()
                            StateLabel(entry: entry)
                        }
                    }.toggleStyle(.checkbox)
                }
                if duplicate { Text("이미 사용 중인 이름입니다.").foregroundStyle(.red) }
                if trimmed.count > 32 { Text("이름은 32자까지 사용할 수 있습니다.").foregroundStyle(.red) }
                if let error { Text(error).foregroundStyle(.red) }
                HStack {
                    if editing != nil { Button("취소", action: reset) }
                    Spacer()
                    Button("묶음 저장") {
                        let group = LaunchGroup(id: editing ?? UUID(), name: trimmed, members: Array(selected))
                        var groups = portal.groups
                        if let index = groups.firstIndex(where: { $0.id == editing }) { groups[index] = group }
                        else { groups.append(group) }
                        save(groups)
                    }.buttonStyle(.borderedProminent)
                        .disabled(trimmed.isEmpty || trimmed.count > 32 || duplicate || selected.isEmpty)
                }
            }.padding(18).panel()
        }
        .alert("묶음을 삭제할까요?", isPresented: Binding(get: { removing != nil },
            set: { if !$0 { removing = nil } }), presenting: removing) { group in
            Button("묶음 삭제", role: .destructive) {
                if portal.loginGroupID == group.id { portal.setLoginGroup(nil) }
                save(portal.groups.filter { $0.id != group.id })
            }
            Button("취소", role: .cancel) {}
        } message: { group in Text("‘\(group.name)’ 목록만 삭제합니다. 각 앱은 그대로 유지됩니다.") }
        .onAppear { loginItem.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            loginItem.refresh()
        }
    }

    func reset() { name = ""; editing = nil; selected = []; error = nil }
    func save(_ groups: [LaunchGroup]) {
        do { try portal.saveGroups(groups); reset() }
        catch { self.error = "묶음을 저장할 수 없습니다. 이름과 선택한 앱을 확인하세요." }
    }
}
