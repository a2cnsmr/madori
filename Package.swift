// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Madori",
    platforms: [.macOS("26.0")],
    products: [
        // ウィンドウ配置の本体。hassha と共有する
        .library(name: "MadoriEngine", targets: ["MadoriEngine"]),
        .library(name: "MadoriCore", targets: ["MadoriCore"]),
    ],
    targets: [
        // 純粋なロジック（モデル・照合・構成キー）。macOS の API に依存しないのでテストしやすい
        .target(name: "MadoriCore"),
        // ウィンドウと Space の操作、保存・復元（Accessibility API・SkyLight・AppKit）
        .target(name: "MadoriEngine", dependencies: ["MadoriCore"]),
        // メニューバーアプリ本体（メニュー、設定、ショートカット、トースト）
        .executableTarget(
            name: "Madori",
            dependencies: ["MadoriCore", "MadoriEngine"],
            linkerSettings: [.linkedFramework("Carbon"), .linkedFramework("ServiceManagement")]
        ),
        .testTarget(name: "MadoriCoreTests", dependencies: ["MadoriCore"]),
        .testTarget(name: "MadoriEngineTests", dependencies: ["MadoriEngine"]),
    ],
    swiftLanguageModes: [.v5]
)
