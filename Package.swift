// swift-tools-version: 6.2.3
import PackageDescription

let package = Package(
    name: "MCPKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "MCPKit", targets: ["MCPKit"]),
        .library(name: "MCPKitServer", targets: ["MCPKitServer"])
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk.git", from: "1.0.0")
    ],
    targets: [
        .target(
            name: "MCPKit",
            path: ".",
            exclude: ["Tests", "Examples", "docs", "spec/README.md", "spec/fixtures", "README.md", "CHANGELOG.md", "LICENSE", "Sources/MCPKitServer", "Sources/ExampleHelper"],
            sources: ["Sources/MCPKit"],
            resources: [.copy("spec/agents.json")]
        ),
        .testTarget(name: "MCPKitTests", dependencies: ["MCPKit"]),
        .target(name: "MCPKitServer", dependencies: [.product(name: "MCP", package: "swift-sdk")]),
        .executableTarget(name: "ExampleHelper", dependencies: ["MCPKitServer"]),
        .executableTarget(name: "FilmCraft", dependencies: ["MCPKit", "MCPKitServer"], path: "Examples/FilmCraft/App"),
        .testTarget(name: "MCPKitServerTests", dependencies: ["MCPKitServer"])
    ],
    swiftLanguageModes: [.v6]
)
