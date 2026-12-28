// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Revall",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Revall", targets: ["Revall"])
    ],
    targets: [
        // 検索と指摘の規則。画面にもファイルにも触れない
        .target(name: "RevallCore"),
        // PDF とフォルダの読み書き、Mac 内蔵の言語モデル。すべて Mac の中で行う
        .target(name: "RevallDocuments", dependencies: ["RevallCore"]),
        // 画面で共用する部品と寸法 (docs/design-system.md)。データの読み書きはしない
        .target(name: "RevallDesign"),
        // 画面
        .executableTarget(
            name: "Revall", dependencies: ["RevallCore", "RevallDesign", "RevallDocuments"]),
        .testTarget(name: "RevallCoreTests", dependencies: ["RevallCore"]),
        .testTarget(name: "RevallDocumentsTests", dependencies: ["RevallDocuments"]),
        .testTarget(name: "RevallDesignTests", dependencies: ["RevallDesign"]),
        .testTarget(name: "RevallTests", dependencies: ["Revall"]),
    ],
    swiftLanguageModes: [.v6]
)
