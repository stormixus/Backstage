import BackUI
import SwiftUI

struct AppDetail: View {
    let entry: Entry
    @Environment(Portal.self) private var portal
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 16) {
                AppIcon(entry: entry, size: 92)
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.id).font(.largeTitle.bold())
                    Text(entry.product.category).foregroundStyle(.secondary)
                }
                Spacer()
                if entry.canStop && !portal.busy.contains(entry.id) {
                    Button("재시작…", systemImage: "arrow.clockwise") { portal.request(.restart, entry: entry) }
                        .controlSize(.large).accessibilityLabel("\(entry.id) 재시작")
                }
                AppControl(entry: entry).controlSize(.large)
            }
            Text(entry.product.summary).font(.title3)
            VStack(spacing: 16) {
                LabeledContent("상태") { StateLabel(entry: entry) }
                if !entry.pids.isEmpty {
                    Divider()
                    ResourceLabel(entry: entry)
                    Divider()
                    LabeledContent("프로세스 ID", value: entry.pids.map(String.init).joined(separator: ", "))
                }
                if let active = entry.activeURL, active.path != entry.installation?.url.path {
                    Divider()
                    LabeledContent("실행 위치", value: active.path)
                }
                if let install = entry.installation {
                    Divider()
                    LabeledContent("선택한 버전", value: "\(install.version) (빌드 \(install.build))")
                    Divider()
                    LabeledContent("선택한 위치") {
                        Text(install.url.path).multilineTextAlignment(.trailing).textSelection(.enabled)
                    }
                }
                if let id = entry.product.bundleID {
                    Divider()
                    LabeledContent("번들 ID", value: id).textSelection(.enabled)
                }
            }.padding(20).panel()
            if entry.legacy {
                Text("구버전이 실행 중입니다. 해당 앱에서 직접 종료한 뒤 다시 실행하세요.")
            } else if entry.pids.count > 1 {
                Text("여러 인스턴스가 실행 중입니다. 각 앱에서 직접 종료하세요.")
            } else if entry.status == .running && !entry.canStop {
                Text("실행 중인 사본과 선택한 빌드가 일치하지 않습니다. 실행 중인 앱에서 직접 종료하세요.")
            } else if let install = entry.installation {
                Button("Finder에서 보기", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([install.url])
                }
            } else {
                Text(entry.status == .planned ? "아직 실행 가능한 빌드가 없습니다." : "응용 프로그램 폴더와 프로젝트의 dist 폴더에서 앱을 찾을 수 없습니다.")
                    .foregroundStyle(.secondary)
            }
            PermissionCard(product: entry.product)
            if let manager = ManagedCopy.local(entry.product) { InstallationCard(copy: manager) }
        }
    }
}
