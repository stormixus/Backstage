import SwiftUI
import BackCore
import BackIPC

struct PreferencesView: View {
    let portal: Portal
    @State private var draft = Preferences()
    @State private var message = ""
    @State private var restore: PortalBackup?
    @State private var checking = false
    @State private var previous: RestorePoint?
    @State private var undoing = false
    @State private var imported: String?
    var body: some View {
        VStack(spacing: 0) {
            Form {
                LoginSettings()
                Section("포털") {
                    Toggle("VoiceOver로 외부 상태 변화 알림", isOn: $draft.announce)
                    Picker("상태 재확인 간격", selection: $draft.refreshSeconds) {
                        ForEach([5,10,30,60], id: \.self) { Text("\($0)초").tag($0) }
                    }
                }
                Section("단축키 비교") {
                    Text("비교표에서 중복된 조합을 찾습니다. 실제 단축키 등록 여부는 각 앱에서 확인하세요.").foregroundStyle(.secondary)
                    ForEach(Preferences.bindings.indices, id: \.self) { index in
                        TextField(Preferences.bindings[index], text: $draft.shortcuts[index])
                    }
                    Button("Clipback 단축키 불러오기…") {
                        if let combo = ShortcutImport.clipback() { imported = combo }
                        else { message = "저장된 조합을 확인할 수 없습니다. Clipback 기본값은 ⇧⌘V입니다." }
                    }
                    .alert("Clipback 비교값을 바꿀까요?", isPresented: Binding(
                        get: { imported != nil }, set: { if !$0 { imported = nil } }
                    ), presenting: imported) { combo in
                        Button("적용") { draft.shortcuts[0] = combo }
                        Button("취소", role: .cancel) {}
                    } message: { combo in
                        Text("\(draft.shortcuts[0]) → \(combo)\n비교표만 바뀝니다. 유지하려면 저장하세요.")
                    }
                    Button("충돌 검사") {
                        do {
                            let data = try draft.encoded()
                            checking = true
                            Task {
                                defer { checking = false }
                                let conflicts = await checkShortcuts(data)
                                guard data == (try? draft.encoded()) else { return }
                                if let conflicts {
                                    message = conflicts.isEmpty ? "XPC 검사 완료 · 중복 없음" : conflicts.joined(separator: "\n")
                                } else { message = "검사 서비스에 연결하지 못했습니다." }
                            }
                        } catch { message = error.localizedDescription }
                    }.disabled(checking)
                }
                Section("백업과 복원") {
                    Text("포털 설정, 앱 묶음과 단축키 비교표를 저장합니다. 로그인, 권한, 개별 앱 데이터는 제외됩니다.")
                    if draft != portal.preferences {
                        Text("백업에는 저장한 값이 들어갑니다. 복원하려면 먼저 변경 사항을 저장하거나 취소하세요.").foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("백업 저장…", action: export)
                        Button("복원…", action: load).disabled(draft != portal.preferences)
                        if let previous, previous.isCurrent(settings: portal.preferences, groups: portal.groups) {
                            Button("복원 취소…") { undoing = true; restore = previous.before }
                                .disabled(draft != portal.preferences)
                        }
                    }
                }
            }.formStyle(.grouped)
            Divider()
            HStack {
                Text(message).font(.callout).textSelection(.enabled)
                Spacer()
                Button("변경 취소") { draft = portal.preferences }
                Button("저장") { save(draft) }.buttonStyle(.borderedProminent)
            }.padding()
        }
        .frame(width: 540, height: 620)
        .onAppear { draft = portal.preferences }
        .onChange(of: draft) { if draft != portal.preferences { message = "" } }
        .alert("저장된 포털 설정을 바꿀까요?", isPresented: Binding(
            get: { restore != nil }, set: { if !$0 { restore = nil } }
        ), presenting: restore) { value in
            Button("복원", role: .destructive) { restoreBackup(value) }
            Button("취소", role: .cancel) {}
        } message: { value in
            Text("\(value.summary)\n재확인 간격 \(value.settings.refreshSeconds)초 · VoiceOver 알림 \(value.settings.announce ? "켬" : "끔") · 변경된 조합 \(zip(value.settings.shortcuts, portal.preferences.shortcuts).filter { $0 != $1 }.count)개 · 충돌 \(value.settings.conflicts.count)건")
        }
    }

    func save(_ value: Preferences) {
        do {
            try portal.apply(value)
            draft = portal.preferences
            message = "저장했습니다."
        } catch { message = error.localizedDescription }
    }

    func restoreBackup(_ backup: PortalBackup) {
        do {
            guard draft == portal.preferences,
                  !undoing || previous?.isCurrent(settings: portal.preferences, groups: portal.groups) == true else {
                message = "설정이나 묶음이 변경되어 복원하지 않았습니다."
                return
            }
            let prior = PortalBackup(settings: portal.preferences, groups: backup.groups == nil ? nil : portal.groups)
            // Validate the full snapshot before writing either preference.
            _ = try backup.encoded()
            if let groups = backup.groups { try portal.saveGroups(groups) }
            try portal.apply(backup.settings)
            previous = undoing ? nil : RestorePoint(before: prior, applied: backup)
            draft = portal.preferences
            message = "복원했습니다."
        } catch { message = error.localizedDescription }
    }

    func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Backstage.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try PortalBackup(settings: portal.preferences, groups: portal.groups).encoded().write(to: url, options: .atomic)
            message = "백업을 저장했습니다."
        } catch { message = error.localizedDescription }
    }

    func load() {
        undoing = false
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            restore = try PortalBackup.decode(file.read(upToCount: PortalBackup.limit + 1) ?? Data())
        } catch { message = error.localizedDescription }
    }
}
