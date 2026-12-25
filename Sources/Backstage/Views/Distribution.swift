import SwiftUI
import Sparkle
import BackUpdater
import BackUI

@MainActor
enum Updates {
    static let configured = Validation.feed(Bundle.main.infoDictionary ?? [:]) != nil
    static let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
    static var started = false
    static func check() {
        guard configured else { return }
        if !started {
            controller.startUpdater()
            started = true
        }
        controller.checkForUpdates(nil)
    }
}

struct Releases: View {
    let entries: [Entry]
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Backstage " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"))
                .font(.largeTitle.bold())
            Text("이번 버전의 변경 사항").font(.headline)
            Text("설정에서 로그인 항목 등록 상태와 마지막 자동 실행 시각을 따로 확인할 수 있습니다. 업데이트 배포 전 내장 구성요소의 서명 검사도 강화했습니다.")
            Button("Backstage 업데이트 확인…", action: Updates.check).disabled(!Updates.configured)
            if !Updates.configured {
                Text("Sparkle 업데이트 피드와 공개키가 설정되지 않은 로컬 빌드입니다.")
                    .foregroundStyle(.secondary)
            }
            Divider()
            Text("개별 앱 버전").font(.title2.bold())
            ForEach(entries) { entry in
                LabeledContent(entry.id, value: entry.installation.map { "\($0.version) (빌드 \($0.build))" } ?? entry.status.rawValue)
            }
            Text("개별 앱의 배포 피드는 연결되지 않았습니다. 앱 상세에서 로컬 설치 사본을 관리할 수 있습니다.").foregroundStyle(.secondary)
        }.padding(22).panel()
    }
}

struct InstallationCard: View {
    let copy: ManagedCopy
    @Environment(Portal.self) private var portal
    @State private var saved: ManagedCopy.Receipt?
    @State private var occupied = false
    @State private var confirm = false
    @State private var message = ""

    private func read() {
        occupied = FileManager.default.fileExists(atPath: copy.target.path)
        saved = UserDefaults.standard.data(forKey: copy.receiptKey).flatMap { try? JSONDecoder().decode(ManagedCopy.Receipt.self, from: $0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("사용자 응용 프로그램", systemImage: "shippingbox").font(.headline)
            Text(copy.target.path).textSelection(.enabled)
            if occupied && saved == nil {
                Text("기존 사본은 Backstage에서 변경하지 않습니다.")
            } else {
                Button(occupied ? "설치 사본 제거…" : "dist 사본 설치…") { confirm = true }
                    .disabled(portal.busy.contains(copy.product.id))
            }
            if !message.isEmpty { Text(message) }
            Text("원본 dist가 실행 우선입니다. 임시 서명 검사는 개발자 신원을 보장하지 않습니다.").foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(20).panel()
        .onAppear(perform: read)
        .alert(occupied ? "설치 사본을 휴지통으로 옮길까요?" : "로컬 빌드를 복사할까요?", isPresented: $confirm) {
            if occupied, let saved {
                Button("휴지통으로 이동", role: .destructive) { perform(removing: saved) }
            } else if !occupied { Button("설치") { perform(removing: nil) } }
            Button("취소", role: .cancel) {}
        } message: {
            Text("\(copy.product.bundleID ?? "")\n\(occupied ? "앱 데이터와 원본은 유지됩니다." : copy.source.path)\n대상  \(copy.target.path)")
        }
    }

    func perform(removing receipt: ManagedCopy.Receipt?) {
        let manager = copy
        guard portal.busy.insert(manager.product.id).inserted else { return }
        message = "경로와 서명을 확인하는 중…"
        Task {
            defer { portal.busy.remove(manager.product.id); read() }
            do {
                if let receipt {
                    try await Task.detached {
                        try manager.remove(receipt, running: {
                            guard let id = manager.product.bundleID else { return true }
                            return !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
                        }, trash: { url in try FileManager.default.trashItem(at: url, resultingItemURL: nil) })
                    }.value
                    UserDefaults.standard.removeObject(forKey: manager.receiptKey)
                    message = "설치 사본을 휴지통으로 옮겼습니다."
                } else {
                    let installed = try await Task.detached { try manager.install() }.value
                    UserDefaults.standard.set(try JSONEncoder().encode(installed), forKey: manager.receiptKey)
                    message = "설치했습니다."
                }
                await portal.refresh()
            } catch { message = error.localizedDescription }
        }
    }
}
