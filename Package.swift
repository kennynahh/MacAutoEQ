// swift-tools-version:6.2
import PackageDescription
import Foundation

// Needs Xcode 26 (macOS 26 SDK). Building with an older SDK makes macOS draw
// the panel in the old style: square corners, no Liquid Glass.

// Embeds Support/Info.plist in the binary so `swift run` and Xcode runs also
// carry the audio-capture permission text. scripts/build-app.sh makes a real .app.
let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path

let package = Package(
    name: "MenuBarEQ",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "MenuBarEQ",
            dependencies: ["AutoEQImporter"],
            path: "Sources/MenuBarEQ",
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "\(packageRoot)/Support/Info.plist",
                ]),
            ]
        ),
        // AutoEQ search + download (copied from the standalone autoeq-importer package).
        .target(name: "AutoEQImporter", path: "Sources/AutoEQImporter"),
        .testTarget(name: "MenuBarEQTests", dependencies: ["MenuBarEQ"], path: "Tests/MenuBarEQTests"),
        .testTarget(name: "AutoEQImporterTests", dependencies: ["AutoEQImporter"], path: "Tests/AutoEQImporterTests"),
    ],
    swiftLanguageModes: [.v5]
)
