// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "novrin-panel",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../novrin-kit")],
    targets: [
        .target(name: "PanelCore"),
        .executableTarget(name: "NovrinPanel", dependencies: [
            "PanelCore", .product(name: "NovrinKit", package: "novrin-kit"), .product(name: "NovrinUI", package: "novrin-kit"),
        ]),
        .testTarget(name: "PanelCoreTests", dependencies: ["PanelCore"]),
        .testTarget(name: "NovrinPanelTests", dependencies: ["NovrinPanel"]),
    ],
    swiftLanguageModes: [.v6]
)
