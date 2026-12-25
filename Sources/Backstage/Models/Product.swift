import Foundation

struct Product: Hashable, Identifiable, Sendable {
    let id: String
    let bundleID: String?
    let category: String
    let summary: String

    static let catalog = [
        Product(id: "Clipback", bundleID: "com.clipback.local.mac", category: "클립보드", summary: "복사한 내용을 기록하고 이전 항목을 찾아 다시 붙여넣습니다."),
        Product(id: "Snapback", bundleID: "app.snapback.capture", category: "화면 캡처 · OCR", summary: "화면을 캡처하고 이미지에서 텍스트를 추출합니다."),
        Product(id: "Folderback", bundleID: "com.folderback.app", category: "Finder · 파일 관리", summary: "Finder와 파일 대화상자에서 자주 쓰는 폴더에 빠르게 접근합니다."),
        Product(id: "Tuckback", bundleID: "local.tuckback.Tuckback", category: "메뉴 막대", summary: "메뉴 막대 아이콘을 정리하고 필요한 항목만 표시합니다."),
        Product(id: "Notchback", bundleID: nil, category: "노치", summary: "노치 주변에서 파일을 임시 보관하는 기능을 준비하고 있습니다.")
    ]
}

struct Installation: Equatable, Sendable {
    let url: URL
    let version: String
    let build: String
}

enum Status: String, CaseIterable {
    case running = "실행 중", ready = "실행 가능", missing = "미설치", planned = "개발 중"
}

struct Entry: Identifiable, Equatable {
    let product: Product
    var installation: Installation?
    var pids: [Int32] = []
    var activeURL: URL?
    var legacy = false
    var id: String { product.id }
    var status: Status {
        if product.bundleID == nil { return .planned }
        if !pids.isEmpty { return .running }
        return installation == nil ? .missing : .ready
    }
}

extension Entry {
    // Every word must appear in the name, category or description.
    func matches(_ query: String) -> Bool {
        let text = [id, product.category, product.summary].joined(separator: " ")
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedStandardContains($0) }
    }

    var spokenStatus: String {
        status == .planned ? "개발 중, 아직 실행 가능한 빌드가 없습니다" : status.rawValue
    }

    static func changes(from previous: [Entry]?, to current: [Entry], excluding busy: Set<String>) -> [String] {
        guard let previous else { return [] }
        return current.compactMap { entry in
            guard !busy.contains(entry.id), let old = previous.first(where: { $0.id == entry.id }),
                  old.status != entry.status else { return nil }
            let status = old.status == .running && entry.status == .ready ? "종료됨" : entry.spokenStatus
            return "\(entry.id) \(status)"
        }
    }
}
