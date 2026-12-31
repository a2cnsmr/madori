import Foundation

/// 保存・復元・タイル配置が使う設定。保存の仕方は、使う側のアプリが決める
public protocol LayoutSettings: AnyObject {
    var autoOnDisplayChange: Bool { get }
    var autoOnWake: Bool { get }
    var autoOnAppLaunch: Bool { get }
    var autoSwitchSpaces: Bool { get }
    /// 保存も復元もタイル配置もしないアプリか
    func isExcluded(_ bundleID: String) -> Bool

    /// 自動復元の待ち時間（SPEC 5.7）
    var settleQuietSeconds: Double { get }
    var settleAfterWakeSeconds: Double { get }
    /// アプリ起動後、ウィンドウの出現を見張る秒数（SPEC 3.5）
    var appLaunchWatchSeconds: Double { get }
}

public extension LayoutSettings {
    var settleQuietSeconds: Double { 6 }
    var settleAfterWakeSeconds: Double { 10 }
    var appLaunchWatchSeconds: Double { 30 }
}
