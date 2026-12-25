// swift-tools-version: 6.0
import PackageDescription
let kit: [Target.Dependency] = ["BackCore", "BackIPC", "BackUI", "BackUpdater"].map { .product(name: $0, package: "BackKit") }
let package = Package(name: "Backstage", platforms: [.macOS(.v14)],
    dependencies: [.package(path: "BackKit")], targets: [
        .binaryTarget(name: "Sparkle", path: ".build/Sparkle.zip"),
        .executableTarget(name: "Backstage", dependencies: kit + ["Sparkle"],
            linkerSettings: [.unsafeFlags(["-Xlinker","-rpath","-Xlinker","@executable_path/../Frameworks"])]),
        .executableTarget(name: "BackstageWorker", dependencies: kit),
        .testTarget(name: "BackstageTests", dependencies: ["Backstage"] + kit)
    ])
