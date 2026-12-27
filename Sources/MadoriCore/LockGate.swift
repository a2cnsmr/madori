import Foundation

/// 画面のロック中と、解除の直後は復元しないようにする判定（SPEC 5.7）。
/// ロック中は、表示中の Space のウィンドウがアクセシビリティAPIから見えず、「見つからない」になる
public struct LockGate: Equatable, Sendable {
    /// 解除されてから、ウィンドウが見えるようになるまで待つ秒数
    public var minAfterUnlock: TimeInterval
    public private(set) var isLocked = false
    private var unlockedAt: Date?

    public init(minAfterUnlock: TimeInterval = 2) { self.minAfterUnlock = minAfterUnlock }

    /// 今のロックの状態を伝える。ロック中から変わったときを、解除された時刻とみなす
    public mutating func update(locked: Bool, at t: Date) {
        if isLocked, !locked { unlockedAt = t }
        isLocked = locked
    }

    /// 解除の通知が来た。ロック中と気づく前に解除されていても、解除の直後だと分かる
    public mutating func noteUnlocked(at t: Date) {
        isLocked = false
        unlockedAt = t
    }

    /// 復元してよいか
    public func isOpen(at now: Date) -> Bool {
        guard !isLocked else { return false }
        guard let unlockedAt else { return true }
        return now.timeIntervalSince(unlockedAt) >= minAfterUnlock
    }
}
