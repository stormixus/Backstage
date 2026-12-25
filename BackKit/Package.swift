// swift-tools-version: 6.0
import PackageDescription
let modules = ["BackCore", "BackUI", "BackIPC", "BackUpdater"]
let package = Package(name: "BackKit", platforms: [.macOS(.v14)],
                      products: modules.map { .library(name: $0, targets: [$0]) },
                      targets: modules.map { .target(name: $0) })
