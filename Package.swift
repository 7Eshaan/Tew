// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tew",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "TewCore", targets: ["TewCore"]),
        .executable(name: "Tew", targets: ["Tew"]),
        .executable(name: "TewHook", targets: ["TewHook"])
    ],
    targets: [
        .target(
            name: "TewCore",
            path: "Sources/TewCore"
        ),
        .executableTarget(
            name: "Tew",
            dependencies: ["TewCore"],
            path: "Sources/Tew",
            resources: [
                .copy("Resources")
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ImageIO"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .executableTarget(
            name: "TewHook",
            dependencies: ["TewCore"],
            path: "Sources/TewHook"
        ),
        .testTarget(
            name: "TewCoreTests",
            dependencies: ["TewCore"],
            path: "Tests/TewCoreTests"
        )
    ]
)
