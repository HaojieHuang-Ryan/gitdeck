// swift-tools-version: 6.1

import PackageDescription

let package = Package(
    name: "GitDeck",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "GitDeck", targets: ["GitDeck"])
    ],
    targets: [
        .systemLibrary(
            name: "GitDeckCoreFFI",
            path: "Sources/GitDeckCoreFFI"
        ),
        .executableTarget(
            name: "GitDeck",
            dependencies: ["GitDeckCoreFFI"],
            path: "Sources/GitDeck",
            resources: [
                .process("Resources")
            ]
        )
    ],
    swiftLanguageModes: [.v5]
)
