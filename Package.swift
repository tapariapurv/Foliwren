// swift-tools-version:5.9
import PackageDescription
let package = Package(name: "Foliwren", platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "Foliwren", path: "Sources/Foliwren")])
