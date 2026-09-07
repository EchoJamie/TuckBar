// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TuckBar",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "TuckBar", targets: ["TuckBar"])],
    targets: [.executableTarget(name: "TuckBar", resources: [.copy("Resources/Brand")])],
    swiftLanguageModes: [.v5]
)
