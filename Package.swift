// swift-tools-version:5.9
// Open this file in Xcode to edit and run Mickbook. Use build.sh to make the .app and .dmg.
import PackageDescription

let package = Package(
    name: "Mickbook",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Mickbook", path: "Sources/Mickbook")
    ]
)
