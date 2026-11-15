// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Kotonoha",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Kotonoha"),
        .testTarget(name: "KotonohaTests", dependencies: ["Kotonoha"]),
    ]
)
