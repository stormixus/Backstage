import Foundation

struct BatchProgress: Equatable {
    let total: Int
    var current = 0
    var item = ""
    var stopping = false

    var canStop: Bool { !stopping && current < total }
    var title: String {
        if stopping { return "현재 요청 확인 중 · 남은 작업 취소" }
        if current == 0 { return "앱 \(total)개 준비 중" }
        return "\(current)/\(total) · \(item)"
    }
}

struct ActivityRecord: Identifiable {
    let id = UUID()
    let date = Date()
    let title: String
    let report: SuitePlan.Report
}
