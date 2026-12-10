// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tew",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "TewSpike", targets: ["TewSpike"])
    ],
    targets: [
        .executableTarget(
            name: "TewSpike",
            path: "Sources/TewSpike",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("SwiftUI")
            ]
        )
    ]
)
