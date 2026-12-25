import AppKit

enum Discovery {
    static func candidates(_ product: Product, portal: URL, registered: URL?) -> [URL] {
        let name = product.id + ".app"
        var urls = [URL]()
        let dist = portal.deletingLastPathComponent()
        let root = dist.deletingLastPathComponent()
        if dist.lastPathComponent == "dist", root.lastPathComponent == "Backstage" {
            urls.append(root.deletingLastPathComponent().appending(path: "\(product.id)/dist/\(name)"))
        }
        urls += [URL(fileURLWithPath: "/Applications").appending(path: name),
                 FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications/\(name)")]
        if let registered {
            let path = registered.resolvingSymlinksInPath()
            let parent = path.deletingLastPathComponent()
            if path.lastPathComponent == name,
               !path.pathComponents.contains(where: { ["backups", ".Trash", ".build"].contains($0) }),
               !(product.id == "Clipback" && parent.lastPathComponent == "Clipback") {
                urls.append(path)
            }
        }
        return urls
    }

    // Read the on-disk manifest on every scan so replaced builds bypass Bundle caching.
    static func inspect(_ url: URL, for product: Product) -> Installation? {
        guard let id = product.bundleID,
              let data = try? Data(contentsOf: url.appending(path: "Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == id,
              info["CFBundlePackageType"] as? String == "APPL",
              let executable = info["CFBundleExecutable"] as? String, executable == product.id,
              FileManager.default.isExecutableFile(atPath: url.appending(path: "Contents/MacOS/\(executable)").path)
        else { return nil }
        return Installation(url: url, version: info["CFBundleShortVersionString"] as? String ?? "—",
                            build: info["CFBundleVersion"] as? String ?? "—")
    }

    static func scan(_ product: Product) -> Installation? {
        guard let id = product.bundleID else { return nil }
        let urls = candidates(product, portal: Bundle.main.bundleURL,
                              registered: NSWorkspace.shared.urlForApplication(withBundleIdentifier: id))
        return urls.lazy.compactMap { inspect($0, for: product) }.first
    }
}
