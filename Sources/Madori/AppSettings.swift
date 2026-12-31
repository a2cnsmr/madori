import Foundation
import Combine
import ServiceManagement
import MadoriEngine

struct HotKeySpec: Codable, Equatable {
    var keyCode: UInt32
    /// Carbon の修飾キー（cmdKey 等）
    var modifiers: UInt32
    var display: String
}

/// 設定（SPEC 5.10）。UserDefaults に保存する
final class AppSettings: ObservableObject, LayoutSettings {
    private let d = UserDefaults.standard

    @Published var autoOnDisplayChange: Bool { didSet { d.set(autoOnDisplayChange, forKey: "autoOnDisplayChange") } }
    @Published var autoOnWake: Bool { didSet { d.set(autoOnWake, forKey: "autoOnWake") } }
    @Published var autoOnAppLaunch: Bool { didSet { d.set(autoOnAppLaunch, forKey: "autoOnAppLaunch") } }
    @Published var autoSwitchSpaces: Bool { didSet { d.set(autoSwitchSpaces, forKey: "autoSwitchSpaces") } }
    @Published var excludedBundleIDs: [String] { didSet { d.set(excludedBundleIDs, forKey: "excludedBundleIDs") } }
    @Published var storeHotKey: HotKeySpec? { didSet { saveHotKey(storeHotKey, "storeHotKey") } }
    @Published var restoreHotKey: HotKeySpec? { didSet { saveHotKey(restoreHotKey, "restoreHotKey") } }
    @Published var tileHotKey: HotKeySpec? { didSet { saveHotKey(tileHotKey, "tileHotKey") } }

    /// 自動復元の待ち時間（SPEC 5.7。画面には出さない）
    var settleQuietSeconds: Double { d.object(forKey: "settleQuietSeconds") as? Double ?? 6 }
    var settleAfterWakeSeconds: Double { d.object(forKey: "settleAfterWakeSeconds") as? Double ?? 10 }
    /// アプリ起動後、ウィンドウの出現を見張る秒数（SPEC 3.5）
    var appLaunchWatchSeconds: Double { d.object(forKey: "appLaunchWatchSeconds") as? Double ?? 30 }

    init() {
        // 自動復元はすべてデフォルト ON（Q2）、Space の自動切り替えはデフォルト OFF（5.5）
        d.register(defaults: ["autoOnDisplayChange": true, "autoOnWake": true, "autoOnAppLaunch": true,
                              "autoSwitchSpaces": false])
        autoOnDisplayChange = d.bool(forKey: "autoOnDisplayChange")
        autoOnWake = d.bool(forKey: "autoOnWake")
        autoOnAppLaunch = d.bool(forKey: "autoOnAppLaunch")
        autoSwitchSpaces = d.bool(forKey: "autoSwitchSpaces")
        excludedBundleIDs = d.stringArray(forKey: "excludedBundleIDs") ?? []
        storeHotKey = Self.loadHotKey(d, "storeHotKey")
        restoreHotKey = Self.loadHotKey(d, "restoreHotKey")
        tileHotKey = Self.loadHotKey(d, "tileHotKey")
    }

    func isExcluded(_ bundleID: String) -> Bool { excludedBundleIDs.contains(bundleID) }

    private func saveHotKey(_ h: HotKeySpec?, _ key: String) {
        if let h, let data = try? JSONEncoder().encode(h) { d.set(data, forKey: key) } else { d.removeObject(forKey: key) }
    }

    private static func loadHotKey(_ d: UserDefaults, _ key: String) -> HotKeySpec? {
        guard let data = d.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HotKeySpec.self, from: data)
    }

    // MARK: ログイン時に起動

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                Log.error("ログイン項目の変更に失敗: \(error)")
            }
            objectWillChange.send()
        }
    }
}
