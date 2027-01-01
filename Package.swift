// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Revall",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Revall", targets: ["Revall"])
    ],
    dependencies: [
        // アプリの更新 (docs/releasing.md)。同梱と署名の手順が版で変わるので、版を固定する
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1")
    ],
    targets: [
        // 検索と指摘の規則。画面にもファイルにも触れない
        .target(name: "RevallCore"),
        // PDF とフォルダの読み書き、Mac 内蔵の言語モデル。すべて Mac の中で行う
        .target(name: "RevallDocuments", dependencies: ["RevallCore"]),
        // 音声認識と、話した内容の読み取り。すべて Mac の中で行う
        .target(name: "RevallVoice", dependencies: ["RevallCore"]),
        // 画面で共用する部品と寸法 (docs/design-system.md)。データの読み書きはしない
        .target(name: "RevallDesign"),
        // 画面
        .executableTarget(
            name: "Revall",
            dependencies: [
                "RevallCore", "RevallDesign", "RevallDocuments", "RevallVoice",
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            // build-app.sh が Sparkle.framework を置く場所
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])
            ]),
        // 日本語をどれだけ正しく読み取れるかを、手元の Mac で確かめる道具。アプリには入らない
        .executableTarget(name: "PhraseCheck", dependencies: ["RevallCore", "RevallVoice"]),
        .testTarget(name: "RevallCoreTests", dependencies: ["RevallCore"]),
        .testTarget(name: "RevallDocumentsTests", dependencies: ["RevallDocuments"]),
        .testTarget(name: "RevallDesignTests", dependencies: ["RevallDesign"]),
        .testTarget(name: "RevallTests", dependencies: ["Revall"]),
    ],
    swiftLanguageModes: [.v6]
)
