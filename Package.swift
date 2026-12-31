// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AgentTerminal",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "AgentTerminal", targets: ["AgentTerminal"]),
    ],
    dependencies: [
        .package(url: "https://github.com/migueldeicaza/SwiftTerm.git", exact: "1.21.0"),
    ],
    targets: [
        .target(
            name: "AgentCore",
            path: "Sources/AgentCore"
        ),
        .executableTarget(
            name: "AgentTerminal",
            dependencies: [
                "AgentCore",
                .product(name: "SwiftTerm", package: "SwiftTerm"),
            ],
            path: "Sources/AgentTerminal"
        ),
        .testTarget(
            name: "AgentCoreTests",
            dependencies: ["AgentCore"],
            path: "Tests/AgentCoreTests"
        ),
        .testTarget(
            name: "AgentTerminalTests",
            dependencies: ["AgentTerminal", "AgentCore"],
            path: "Tests/AgentTerminalTests"
        ),
    ],
    swiftLanguageModes: [.v5]
)