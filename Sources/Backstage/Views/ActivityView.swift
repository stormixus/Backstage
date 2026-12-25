import SwiftUI
import BackUI

struct BatchBar: View {
    let progress: BatchProgress
    @Environment(Portal.self) private var portal

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(progress.title).font(.headline).monospacedDigit()
                ProgressView(value: Double(max(0, progress.current - 1)), total: Double(progress.total))
                    .accessibilityLabel("처리한 앱")
            }
            if progress.total > 1 {
                Button("남은 작업 취소") { portal.cancelRemaining() }
                    .disabled(!progress.canStop)
                    .help("이미 보낸 요청은 유지하고 다음 앱부터 건너뜁니다.")
            }
        }.padding().background(.bar)
    }
}

struct ActivityView: View {
    @Environment(Portal.self) private var portal
    @State private var clearing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("작업 기록").font(.largeTitle.bold())
                Spacer()
                Button("기록 지우기…") { clearing = true }.disabled(portal.history.isEmpty)
            }
            Text("확인 후 진행했거나 로그인 시 자동 실행한 최근 작업 20개를 표시합니다. Backstage를 종료하면 기록이 지워집니다.")
                .foregroundStyle(.secondary)
            if portal.history.isEmpty {
                ContentUnavailableView("아직 작업 기록이 없습니다", systemImage: "clock")
                    .frame(maxWidth: .infinity, minHeight: 220)
            }
            ForEach(portal.history) { record in
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(record.title).font(.headline)
                        Spacer()
                        Text(record.date, style: .time).foregroundStyle(.secondary)
                    }
                    Text(record.report.text).textSelection(.enabled)
                    if !record.report.retryable.isEmpty {
                        Button("미완료 앱 다시 실행…") { portal.retry(record) }
                            .disabled(portal.progress != nil)
                            .help("현재 실행 상태와 선택한 빌드를 다시 확인합니다.")
                    }
                }.padding(18).panel()
            }
        }
        .alert("작업 기록을 지울까요?", isPresented: $clearing) {
            Button("지우기", role: .destructive) { portal.clearHistory() }
            Button("취소", role: .cancel) {}
        } message: { Text("실행 중인 앱과 저장한 묶음은 그대로 유지됩니다.") }
    }
}
