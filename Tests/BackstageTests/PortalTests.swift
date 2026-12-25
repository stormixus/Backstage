import AppKit
import Testing
@testable import Backstage

@MainActor
struct PortalTests {
    @Test func catalogStates() {
        let clip = Product.catalog[0]
        #expect(Entry(product: clip).status == .missing)
        #expect(Entry(product: Product.catalog[4]).status == .planned)
        #expect(Entry(product: clip, pids: [1]).status == .running)
        #expect(!Lifecycle.matches(clip, identifier: "unrelated", url: URL(fileURLWithPath: "/Applications/Clipback.app")))
        #expect(!Lifecycle.matches(Product.catalog[3], identifier: "fixture", url: nil))
    }

    @Test func preferredCopyAndLegacy() {
        let clip = Product.catalog[0]
        let portal = URL(fileURLWithPath: "/Projects/Backstage/dist/Backstage.app")
        let old = URL(fileURLWithPath: "/Projects/Clipback/Clipback.app")
        let choices = Discovery.candidates(clip, portal: portal, registered: old)
        #expect(choices.first?.path == "/Projects/Clipback/dist/Clipback.app")
        #expect(!choices.contains(old))
        #expect(Lifecycle.matches(clip, identifier: nil, url: old))
        #expect(Lifecycle.matches(clip, identifier: nil, url: nil, executable: old.appending(path: "Contents/MacOS/Clipback")))
        let backup = URL(fileURLWithPath: "/Projects/Clipback/dist/backups/Clipback.app")
        #expect(!Discovery.candidates(clip, portal: portal, registered: backup).contains(backup))
    }

    @Test func isolatedLifecycle() async throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: temp) }
        let id = "local.backstage.fixture." + UUID().uuidString
        let product = Product(id: "PortalFixture", bundleID: id, category: "", summary: "")
        let app = temp.appending(path: "PortalFixture.app")
        let macos = app.appending(path: "Contents/MacOS")
        try fm.createDirectory(at: macos, withIntermediateDirectories: true)
        let manifest: [String: Any] = ["CFBundlePackageType":"APPL", "CFBundleExecutable":product.id,
                                      "CFBundleIdentifier":id, "LSUIElement":true, "CFBundleVersion":"1"]
        try PropertyListSerialization.data(fromPropertyList: manifest, format: .xml, options: 0)
            .write(to: app.appending(path: "Contents/Info.plist"))
        #expect(Discovery.inspect(app, for: product) == nil)
        let source = temp.appending(path: "main.swift")
        try """
        import AppKit
        let app = NSApplication.shared
        DispatchQueue.main.asyncAfter(deadline: .now()+20) { app.terminate(nil) }
        app.run()
        """.write(to: source, atomically: true, encoding: .utf8)
        let compiler = Process()
        compiler.executableURL = URL(fileURLWithPath: "/usr/bin/swiftc")
        compiler.arguments = [source.path, "-o", macos.appending(path: product.id).path]
        try compiler.run()
        compiler.waitUntilExit()
        try #require(compiler.terminationStatus == 0)
        let fake = Product(id: product.id, bundleID: "wrong.id", category: "", summary: "")
        #expect(Discovery.inspect(app, for: fake) == nil)
        let install = try #require(Discovery.inspect(app, for: product))
        let entry = Entry(product: product, installation: install)
        #expect(entry.status == .ready)
        let portal = Portal()
        portal.perform(entry)
        portal.perform(entry)
        #expect(portal.busy.count == 1)
        for _ in 0..<100 where !portal.busy.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(portal.problem == nil)
        let apps = Lifecycle.running(product)
        #expect(apps.count == 1)
        let instance = try #require(apps.first)
        do {
            try await Lifecycle.launch(product, at: app)
            Issue.record("Duplicate launch accepted")
        } catch Lifecycle.Failure.changed {}
        do {
            try await Lifecycle.quit(product, pid: -1)
            Issue.record("Stale PID accepted")
        } catch Lifecycle.Failure.changed {}
        try await Lifecycle.quit(product, pid: instance.processIdentifier)
        #expect(instance.isTerminated)
        #expect(Lifecycle.running(product).isEmpty)
    }
}

extension PortalTests {
    @Test func announcementPolicy() {
        let clip = Product.catalog[0]
        let ready = Entry(product: clip, installation: Installation(url: URL(fileURLWithPath: "/example"), version: "1", build: "1"))
        var running = ready
        running.pids = [11]
        #expect(Entry.changes(from: nil, to: [running], excluding: []).isEmpty)
        #expect(Entry.changes(from: [running], to: [running], excluding: []).isEmpty)
        #expect(Entry.changes(from: [ready], to: [running], excluding: [clip.id]).isEmpty)
        #expect(Entry.changes(from: [ready], to: [running], excluding: []) == ["Clipback 실행 중"])
        #expect(Entry.changes(from: [running], to: [ready], excluding: []) == ["Clipback 종료됨"])
        #expect(Entry(product: Product.catalog[4]).spokenStatus.contains("빌드가 없습니다"))
    }

    @Test func filteredFocus() {
        let before = ["A", "B", "C"]
        #expect(PortalFocus.action("B").replacement(before: before, after: ["A","C"]) == .detail("C"))
        #expect(PortalFocus.detail("C").replacement(before: before, after: ["A","B"]) == .detail("B"))
        #expect(PortalFocus.detail("A").replacement(before: before, after: []) == .search)
        #expect(PortalFocus.detail("B").replacement(before: before, after: ["B"]) == nil)
        #expect(PortalFocus.search.replacement(before: before, after: []) == nil)
        #expect(PortalFocus.filter.replacement(before: before, after: []) == nil)
    }
}

extension PortalTests {
    @Test func systemGuidance() {
        #expect(Product.catalog.compactMap { PermissionGuide.guide(for: $0) }.count == 4)
        #expect(PermissionGuide.guide(for: Product.catalog[1])?.0 == .recording)
        #expect(PermissionGuide.guide(for: Product.catalog[4]) == nil)
        #expect(LoginSettings.description(.requiresApproval) != LoginSettings.description(.enabled))
        #expect(LoginSettings.description(.notFound) != LoginSettings.description(.notRegistered))
    }
}

import BackCore
extension PortalTests {
    @Test func backupAndConflicts() throws {
        var value = Preferences()
        #expect(try Preferences.decode(value.encoded()) == value)
        let duplicate = Data(#"{"schema":1,"schema":1,"announce":true,"refreshSeconds":10,"shortcuts":["⌘A","⌘B","⌘C","⌘D","⌘E","⌘F","⌘G"]}"#.utf8)
        #expect(throws: Error.self) { try Preferences.decode(duplicate) }
        #expect(throws: Error.self) { try Preferences.decode(Data("{".utf8)) }
        value.shortcuts[1] = "⌘⇧v"
        #expect(try Preferences.decode(value.encoded()).conflicts == ["⇧⌘V  Clipback · Folderback"])
        value.schema = 2
        #expect(throws: Error.self) { try value.encoded() }
        value.schema = 1
        value.refreshSeconds = -1
        #expect(throws: Error.self) { try value.encoded() }
        #expect(throws: Error.self) { try Preferences.decode(Data(repeating: 32, count: 16385)) }
        #expect(throws: Error.self) { try Preferences.normalized("⌘⌘X") }
    }
}

import BackUpdater
extension PortalTests {
    @Test func managedInstall() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.resolvingSymlinksInPath().appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let product = Product(id: "ManagedFixture", bundleID: "local.backstage.managedfixture", category: "", summary: "")
        let copy = ManagedCopy(product: product, projects: root, applications: root.appending(path: "Applications"))
        let mac = copy.source.appending(path: "Contents/MacOS")
        try fm.createDirectory(at: mac, withIntermediateDirectories: true)
        let manifest = ["CFBundleIdentifier": product.bundleID!, "CFBundleName": product.id,
                        "CFBundlePackageType": "APPL", "CFBundleExecutable": product.id, "CFBundleVersion":"1"]
        try PropertyListSerialization.data(fromPropertyList: manifest, format: .xml, options: 0)
            .write(to: copy.source.appending(path: "Contents/Info.plist"))
        try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: mac.appending(path: product.id))
        #expect(throws: Error.self) { try copy.install() }
        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["--force", "--sign", "-", "--identifier", product.bundleID!, copy.source.path]
        try sign.run()
        sign.waitUntilExit()
        try #require(sign.terminationStatus == 0)
        let receipt = try copy.install()
        #expect(throws: Error.self) { try copy.install() }
        let original = try copy.receipt(at: copy.source)
        #expect(throws: Error.self) { try copy.remove(original, running: { false }, trash: { _ in Issue.record("source") }) }
        #expect(throws: Error.self) { try copy.remove(receipt, running: { true }, trash: { _ in Issue.record("running") }) }
        try copy.remove(receipt, running: { false }, trash: { try fm.moveItem(at: $0, to: root.appending(path: "TestTrash")) })
        try fm.createSymbolicLink(at: copy.target, withDestinationURL: copy.source)
        #expect(throws: Error.self) { try copy.install() }
        #expect(throws: Error.self) { try copy.remove(receipt, running: { false }, trash: { _ in Issue.record("link") }) }
        #expect(try copy.receipt(at: copy.source) == original)
        #expect(Validation.feed([:]) == nil)
        #expect(Validation.feed(["SUFeedURL": "http://example.com", "SUPublicEDKey": "invalid"]) == nil)
    }
}

extension PortalTests {
    @Test func isolatedClipboard() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let output = folder.appending(path: "sample.txt")
        board.setString("합성 테스트", forType: .string)
        try Handoff.saveText(from: board, at: output)
        #expect(try String(contentsOf: output, encoding: .utf8) == "합성 테스트")
        #expect(throws: Error.self) { try Handoff.saveText(from: board, at: output) }
        board.clearContents()
        let item = NSPasteboardItem()
        item.setString("fixture", forType: .string)
        item.setString("", forType: .init("org.nspasteboard.ConcealedType"))
        board.writeObjects([item])
        #expect(throws: Error.self) { try Handoff.saveText(from: board, at: folder.appending(path: "protected.txt")) }
        let png = folder.appending(path: "fixture.png")
        try Data("invalid".utf8).write(to: png)
        #expect(throws: Error.self) { try Handoff.Picture(png) }
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        let data = try #require(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: png)
        let picture = try Handoff.Picture(png)
        let oldVersion = board.changeCount
        board.clearContents()
        #expect(throws: Error.self) { try picture.copy(to: board, expected: oldVersion) }
        try picture.copy(to: board, expected: board.changeCount)
        #expect(board.data(forType: .png) == data)
        #expect(try Data(contentsOf: png) == data)
        #expect(throws: Error.self) { try Handoff.active(Entry(product: Product.catalog[4])) }
    }
}
