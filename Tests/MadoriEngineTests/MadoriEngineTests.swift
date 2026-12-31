import Foundation
import MadoriCore
import Testing
@testable import MadoriEngine

private func temporaryFolder() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("madori-test-\(UUID().uuidString)")
}

@Test func layoutsAreKeptInTheGivenFile() throws {
    let folder = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let file = folder.appendingPathComponent("sub/layouts.json")
    let layout = Layout(configurationKey: "key", displays: [], windows: [])
    LayoutStore(url: file).upsert(layout)
    #expect(LayoutStore(url: file).layout(forKey: "key")?.id == layout.id)
}

@Test func brokenFileIsKeptAside() throws {
    let folder = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent("layouts.json")
    try Data("broken".utf8).write(to: file)
    #expect(LayoutStore(url: file).layouts.isEmpty)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 2)
}

/// ログの設定は全体で1つなので、続けて確かめる
@Test func titlesAreLoggedOnlyWhenAsked() {
    let folder = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let label = WindowLabel(app: "メモ", title: "秘密")
    #expect(Log.url == nil)
    #expect(label.forLog == "メモ" && "\(label)" == "メモ「秘密」")

    Log.configure(file: folder.appendingPathComponent("a.log"), subsystem: "test", includesTitles: true)
    #expect(label.forLog == "メモ「秘密」")
    Log.configure(file: folder.appendingPathComponent("a.log"), subsystem: "test", includesTitles: false)
    #expect(label.forLog == "メモ")
    #expect(WindowLabel(app: "メモ", title: "").description == "メモ")
}
