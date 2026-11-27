// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Phonon",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Phonon",
            path: "Sources/Phonon"
        )
    ],
    swiftLanguageModes: [.v5]
)
