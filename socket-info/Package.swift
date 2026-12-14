// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SocketInfo",
    platforms: [.macOS("15.4")],
    dependencies: [.package(url: "https://github.com/attaswift/BigInt.git", exact: "5.7.0")],
    targets: [
        .executableTarget(name: "SocketInfo", dependencies: ["BigInt"], resources: [.process("Resources")]),
        .testTarget(name: "SocketInfoTests", dependencies: ["SocketInfo"])
    ]
)
