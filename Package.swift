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
        .executable(name: "TewHook", targets: ["TewHook"]),
        .executable(name: "TewSpike", targets: ["TewSpike"])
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
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreAudio"),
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
        .executableTarget(
            name: "TewSpike",
            path: "Sources/TewSpike",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("ImageIO"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .testTarget(
            name: "TewCoreTests",
            dependencies: ["TewCore"],
            path: "Tests/TewCoreTests"
        )
    ]
)
