// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Madori",
    platforms: [.macOS("27.0")],
    targets: [
        // 純粋なロジック（モデル・照合・構成キー）。macOS の API に依存しないのでテストしやすい
        .target(name: "MadoriCore"),
        // メニューバーアプリ本体（Accessibility API・SkyLight・AppKit）
        .executableTarget(
            name: "Madori",
            dependencies: ["MadoriCore"],
            linkerSettings: [.linkedFramework("Carbon"), .linkedFramework("ServiceManagement")]
        ),
        .testTarget(name: "MadoriCoreTests", dependencies: ["MadoriCore"]),
    ],
    swiftLanguageModes: [.v5]
)
