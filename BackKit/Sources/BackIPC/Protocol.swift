import Foundation

@objc(BackstageInspectorProtocol) public protocol InspectorProtocol {
    func check(_ data: Data, reply: @escaping ([String]?) -> Void)
}

public let serviceName = "local.backstage.portal.inspector"

private final class Request: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<[String]?, Never>?
    let connection = NSXPCConnection(serviceName: serviceName)

    init(_ continuation: CheckedContinuation<[String]?, Never>) { self.continuation = continuation }

    func finish(_ value: [String]?) {
        lock.lock()
        let result = continuation
        continuation = nil
        lock.unlock()
        guard let result else { return }
        connection.invalidate()
        result.resume(returning: value)
    }
}

public func checkShortcuts(_ data: Data) async -> [String]? {
    await withCheckedContinuation { continuation in
        let request = Request(continuation)
        let connection = request.connection
        connection.remoteObjectInterface = NSXPCInterface(with: InspectorProtocol.self)
        connection.invalidationHandler = { [weak request] in request?.finish(nil) }
        connection.interruptionHandler = { [weak request] in request?.finish(nil) }
        connection.resume()
        let proxy = connection.remoteObjectProxyWithErrorHandler { _ in request.finish(nil) }
        guard let inspector = proxy as? InspectorProtocol else { request.finish(nil); return }
        DispatchQueue.global().asyncAfter(deadline: .now()+4) { request.finish(nil) }
        inspector.check(data) { request.finish($0) }
    }
}
