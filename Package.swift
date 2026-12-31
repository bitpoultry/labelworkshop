// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LabelWorkshop",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "LabelWorkshop", path: "Sources/LabelWorkshop")
    ]
)
