// swift-tools-version:5.9
// Lets the engine and its tests build with `swift test`. The app itself is built from FlashcardStudio.xcodeproj.
import PackageDescription

let package = Package(
    name: "FlashcardCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    targets: [
        .target(name: "FlashcardCore", path: "FlashcardStudio/Core"),
        .testTarget(name: "FlashcardCoreTests", dependencies: ["FlashcardCore"], path: "FlashcardStudioTests",
                    resources: [.copy("Fixtures")]),
    ]
)
