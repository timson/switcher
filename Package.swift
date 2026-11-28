// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Switcher",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "SwitcherCore",
            targets: ["SwitcherCore"]
        ),
        .executable(
            name: "Switcher",
            targets: ["Switcher"]
        )
    ],
    targets: [
        .target(
            name: "SwitcherCore",
            path: "Sources/SwitcherCore",
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("AppKit"),
                .linkedFramework("NaturalLanguage")
            ]
        ),
        .executableTarget(
            name: "Switcher",
            dependencies: ["SwitcherCore"],
            path: "Sources/Switcher"
        ),
        .testTarget(
            name: "SwitcherCoreTests",
            dependencies: ["SwitcherCore"],
            path: "Tests/SwitcherCoreTests"
        )
    ]
)
