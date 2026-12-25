import SwiftUI
import BackUI

struct WorkflowView: View {
    @Environment(Portal.self) private var portal
    @State private var picture: Handoff.Picture?
    @State private var boardVersion = 0
    @State private var saved: URL?
    @State private var message = ""
    @State private var preparing = false

    func active(_ name: String) -> Entry? {
        portal.entries.first { $0.id == name && !$0.legacy && $0.pids.count == 1 && !portal.busy.contains(name) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("앱 연동").font(.largeTitle.bold())
            Text("사용할 앱을 먼저 실행하세요. 선택한 작업만 한 번 수행합니다.").foregroundStyle(.secondary)
            if !message.isEmpty {
                Text(message).textSelection(.enabled).padding(12).frame(maxWidth: .infinity, alignment: .leading).panel()
            }
            block("캡처 이미지 → Clipback", "photo.on.rectangle") {
                Text("Snapback에서 저장한 PNG 또는 JPEG를 선택하세요. 복사하면 현재 클립보드가 바뀝니다. Clipback의 감시 설정에 따라 기록되지 않을 수 있습니다.")
                Button("이미지 한 장 선택…", action: choose).disabled(active("Clipback") == nil || preparing)
                if preparing { ProgressView().controlSize(.small) }
            }
            block("클립보드 텍스트 → Folderback", "folder.badge.plus") {
                Text("새 텍스트 파일을 저장하고 선반 열기를 요청합니다. 아래 파일을 선반으로 드래그해 등록하세요.")
                Button("텍스트 한 항목 저장 후 선반 열기…", action: save).disabled(active("Folderback") == nil)
                if let saved {
                    HStack {
                        Label(saved.lastPathComponent, systemImage: "doc.text").draggable(saved)
                        Spacer()
                        Button("Finder에서 보기") { NSWorkspace.shared.activateFileViewerSelecting([saved]) }
                    }
                }
            }
            block("앱 화면 열기", "macwindow.on.rectangle") {
                ForEach(portal.entries.filter { $0.status != .planned }) { entry in
                    HStack {
                        AppIcon(entry: entry, size: 30)
                        Text(entry.id)
                        Spacer()
                        if active(entry.id) != nil {
                            Button(destination(entry)) { open(entry) }
                        } else if entry.status == .ready {
                            AppControl(entry: entry)
                        } else { StateLabel(entry: entry) }
                    }
                }
                Text("Notchback은 실행 가능한 빌드가 없어 임시 보관을 지원하지 않습니다.").foregroundStyle(.secondary)
            }
        }
        .alert("클립보드 내용을 바꿀까요?", isPresented: Binding(
            get: { picture != nil }, set: { if !$0 { picture = nil } }
        ), presenting: picture) { item in
            Button("이미지 복사") {
                do {
                    guard let clip = active("Clipback") else { throw Handoff.Failure.inactive }
                    _ = try Handoff.active(clip)
                    try item.copy(to: .general, expected: boardVersion)
                    message = "이미지 한 장을 복사했습니다. Clipback 패널에서 기록 여부를 확인하세요."
                } catch { message = error.localizedDescription }
            }
            Button("취소", role: .cancel) {}
        } message: { item in Text("\(item.name) · 1개 → 시스템 클립보드\n다른 클립보드 앱도 이 이미지를 읽을 수 있습니다.") }
    }

    func block(_ title: String, _ icon: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon).font(.headline)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(18).panel()
    }

    func destination(_ entry: Entry) -> String {
        switch entry.id {
        case "Snapback": "스튜디오 열기"
        case "Clipback": "패널 열기"
        case "Folderback": "파일 선반 열기"
        case "Tuckback": "아이콘 관리 설정 열기"
        default: "앱 열기"
        }
    }

    func open(_ entry: Entry) {
        guard portal.busy.insert(entry.id).inserted else { return }
        Task {
            defer { portal.busy.remove(entry.id) }
            do {
                if entry.id == "Folderback" { try Handoff.shelf(entry) }
                else { try await Handoff.reopen(entry) }
                message = "\(entry.id)에 열기 요청을 보냈습니다."
            } catch { message = error.localizedDescription }
        }
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        preparing = true
        Task {
            defer { preparing = false }
            do {
                let item = try await Task.detached { try Handoff.Picture(url) }.value
                boardVersion = NSPasteboard.general.changeCount
                picture = item
            } catch { message = error.localizedDescription }
        }
    }

    func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Backstage-\(Int(Date().timeIntervalSince1970)).txt"
        panel.allowedContentTypes = [.plainText]
        panel.message = "클립보드의 일반 텍스트 한 항목을 새 파일로 저장합니다. 기존 파일은 덮어쓰지 않습니다."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            guard let folder = active("Folderback") else { throw Handoff.Failure.inactive }
            _ = try Handoff.active(folder)
            try Handoff.saveText(from: .general, at: url)
            saved = url
            do {
                try Handoff.shelf(folder)
                message = "파일을 저장하고 선반 열기를 요청했습니다."
            } catch { message = "파일은 저장했습니다. 선반을 직접 열어 주세요." }
        } catch { message = error.localizedDescription }
    }
}
