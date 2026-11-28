import Foundation

/// 自動復元のタイミング判定（SPEC 5.7）。
/// 最後の構成変化から quiet 秒、スリープ復帰から minAfterWake 秒たつまで待つ
public struct SettleTimer: Equatable, Sendable {
    public var quiet: TimeInterval
    public var minAfterWake: TimeInterval
    public private(set) var lastChange: Date?
    public private(set) var lastWake: Date?

    public init(quiet: TimeInterval = 6, minAfterWake: TimeInterval = 10) {
        self.quiet = quiet; self.minAfterWake = minAfterWake
    }

    public mutating func noteChange(at t: Date) { lastChange = t }
    public mutating func noteWake(at t: Date) { lastWake = t; lastChange = t }
    public mutating func reset() { lastChange = nil; lastWake = nil }

    /// 実行してよい最も早い時刻
    public var readyAt: Date? {
        guard let lastChange else { return nil }
        var t = lastChange.addingTimeInterval(quiet)
        if let lastWake { t = max(t, lastWake.addingTimeInterval(minAfterWake)) }
        return t
    }

    public func isReady(at now: Date) -> Bool {
        guard let readyAt else { return false }
        return now >= readyAt
    }

    public var wokeSinceReset: Bool { lastWake != nil }
}
