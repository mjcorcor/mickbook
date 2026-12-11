// swift-tools-version:5.9
// Open this file in Xcode to edit and run MickPix. Use build.sh to make the .app and .dmg.
import PackageDescription

let package = Package(
    name: "MickPix",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "MickPix", path: "Sources/MickPix")
    ]
)
