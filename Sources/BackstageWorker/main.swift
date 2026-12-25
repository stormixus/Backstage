import AppKit
import BackCore
import BackIPC

final class Inspector: NSObject, NSXPCListenerDelegate, InspectorProtocol {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        let host = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard connection.effectiveUserIdentifier == geteuid(),
              let peer = NSRunningApplication(processIdentifier: connection.processIdentifier),
              peer.bundleIdentifier == "local.backstage.portal",
              peer.bundleURL?.resolvingSymlinksInPath().path == host.resolvingSymlinksInPath().path else { return false }
        connection.exportedInterface = NSXPCInterface(with: InspectorProtocol.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func check(_ data: Data, reply: @escaping ([String]?) -> Void) {
        reply(try? Preferences.decode(data).conflicts)
    }
}
let delegate = Inspector()
let listener = NSXPCListener.service()
listener.delegate = delegate
listener.resume()
