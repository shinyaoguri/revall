// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Revall",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Revall", targets: ["Revall"])
    ],
    targets: [
        // 画面で共用する部品と寸法 (docs/design-system.md)。データの読み書きはしない
        .target(name: "RevallDesign"),
        // 画面
        .executableTarget(name: "Revall", dependencies: ["RevallDesign"]),
        .testTarget(name: "RevallDesignTests", dependencies: ["RevallDesign"]),
    ],
    swiftLanguageModes: [.v6]
)
