import Foundation
import Combine
import MadoriCore

/// ~/Library/Application Support/Madori/layouts.json の読み書き（SPEC 8章）
final class LayoutStore: ObservableObject {
    @Published private(set) var file = LayoutFile()

    let url: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Madori", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("layouts.json")
    }()

    init() { load() }

    func load() {
        guard let data = try? Data(contentsOf: url) else { return }
        do {
            file = try LayoutFile.decode(data)
        } catch {
            // 壊れたファイルは消さずに退避する（手編集の失敗に備える）
            let bad = url.deletingPathExtension().appendingPathExtension("broken-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: url, to: bad)
            Log.error("layouts.json を読めませんでした（\(error)）。\(bad.lastPathComponent) に退避しました")
        }
    }

    private func save() {
        do {
            try file.encode().write(to: url, options: .atomic)
        } catch {
            Log.error("layouts.json の保存に失敗: \(error)")
        }
    }

    var layouts: [Layout] { file.layouts }

    func layout(forKey key: String) -> Layout? { file.layout(forKey: key) }

    func upsert(_ layout: Layout) { file.upsert(layout); save() }

    func delete(layoutID: UUID) {
        file.layouts.removeAll { $0.id == layoutID }; save()
    }

    func delete(windowID: UUID, in layoutID: UUID) {
        guard let i = file.layouts.firstIndex(where: { $0.id == layoutID }) else { return }
        file.layouts[i].windows.removeAll { $0.id == windowID }; save()
    }

    func rename(layoutID: UUID, to name: String) {
        guard let i = file.layouts.firstIndex(where: { $0.id == layoutID }) else { return }
        let t = name.trimmingCharacters(in: .whitespaces)
        file.layouts[i].name = t.isEmpty ? nil : t; save()
    }
}
