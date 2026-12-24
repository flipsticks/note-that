// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NoteThat",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .library(name: "NoteThatCore", targets: ["NoteThatCore"]),
        .executable(name: "NoteThat", targets: ["NoteThat"])
    ],
    targets: [
        .target(
            name: "NoteThatCore",
            path: "Sources/NoteThatCore",
            resources: [
                .copy("Resources")
            ],
            linkerSettings: [
                .linkedFramework("Speech"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("FoundationModels"),
                .linkedFramework("CoreText"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .executableTarget(
            name: "NoteThat",
            dependencies: ["NoteThatCore"],
            path: "Sources/NoteThat"
        ),
        .testTarget(
            name: "NoteThatTests",
            dependencies: ["NoteThatCore"],
            path: "Tests/NoteThatTests"
        )
    ]
)
