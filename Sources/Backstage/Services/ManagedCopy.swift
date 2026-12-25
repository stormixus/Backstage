import Foundation
import BackUpdater
import AppKit

struct ManagedCopy: Sendable {
    struct Receipt: Codable, Equatable, Sendable {
        let path: String
        let inode: UInt64
        let signature: Data
    }

    enum Failure: LocalizedError {
        case path, occupied, invalid, active, unmanaged
        var errorDescription: String? {
            switch self {
            case .path: "허용된 경로가 아닙니다. 원본 dist와 응용 프로그램 폴더의 링크를 확인하세요."
            case .occupied: "기존 앱을 덮어쓸 수 없습니다. Finder에서 확인하세요."
            case .invalid: "번들 또는 서명을 검증할 수 없습니다. 원본을 다시 빌드하세요."
            case .active: "실행 중인 앱입니다. 먼저 직접 종료하세요."
            case .unmanaged: "설치 기록과 일치하지 않아 제거할 수 없습니다."
            }
        }
    }

    let product: Product
    let projects: URL
    let applications: URL
    var source: URL { projects.appending(path: "\(product.id)/dist/\(product.id).app") }
    var target: URL { applications.appending(path: product.id + ".app") }
    var receiptKey: String { "Installed." + product.id }

    static func local(_ product: Product) -> Self? {
        let dist = Bundle.main.bundleURL.deletingLastPathComponent()
        let root = dist.deletingLastPathComponent()
        guard dist.lastPathComponent == "dist", root.lastPathComponent == "Backstage", product.bundleID != nil else { return nil }
        return Self(product: product, projects: root.deletingLastPathComponent(),
                    applications: FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications"))
    }

    private func checkPath(_ url: URL) throws {
        guard !product.id.contains("/"), !product.id.contains(".."),
              url.standardizedFileURL.path == url.resolvingSymlinksInPath().path,
              (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else { throw Failure.path }
    }

    func receipt(at url: URL) throws -> Receipt {
        try checkPath(url)
        let fm = FileManager.default
        guard let id = product.bundleID, Discovery.inspect(url, for: product) != nil,
              let files = fm.enumerator(at: url, includingPropertiesForKeys: [.isSymbolicLinkKey]),
              let inode = try fm.attributesOfItem(atPath: url.path)[.systemFileNumber] as? NSNumber else { throw Failure.invalid }
        for case let file as URL in files {
            if try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true { throw Failure.path }
        }
        guard let hash = Validation.signature(at: url, id: id) else { throw Failure.invalid }
        return Receipt(path: url.path, inode: inode.uint64Value, signature: hash)
    }

    func install() throws -> Receipt {
        let fm = FileManager.default
        try checkPath(applications)
        try checkPath(target)
        guard !fm.fileExists(atPath: target.path) else { throw Failure.occupied }
        let original = try receipt(at: source)
        try fm.createDirectory(at: applications, withIntermediateDirectories: true)
        try checkPath(applications)
        let temp = applications.appending(path: ".backstage-" + UUID().uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: temp) }
        let staged = temp.appending(path: target.lastPathComponent)
        try fm.copyItem(at: source, to: staged)
        let copy = try receipt(at: staged)
        guard copy.signature == original.signature else { throw Failure.invalid }
        try checkPath(target)
        guard renamex_np(staged.path, target.path, UInt32(RENAME_EXCL)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return Receipt(path: target.path, inode: copy.inode, signature: copy.signature)
    }

    func remove(_ saved: Receipt, running: () -> Bool, trash: (URL) throws -> Void) throws {
        try checkPath(applications)
        guard saved.path == target.path, try receipt(at: target) == saved else { throw Failure.unmanaged }
        guard !running() else { throw Failure.active }
        try trash(target)
    }
}
