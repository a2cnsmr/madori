import Foundation

/// 待機中のウィンドウが手で動かされたかの判定（SPEC 5.5）。
/// Space の切り替え中は、動かしていないウィンドウの座標も約1秒のあいだ横に流れて見える（spike/RESULTS.md）。
/// そのため、ずれて見えてもすぐには決めず、confirm 秒以上たっても同じ位置にあるときだけ「動かされた」とする
public struct FrameWatch: Equatable, Sendable {
    public enum Verdict: Equatable, Sendable {
        case inPlace
        /// ずれて見えるが、まだ決められない。あとでもう一度見る
        case unsettled
        case moved
    }

    /// 待機リストに入れたときの位置
    public private(set) var expected: Rect
    /// expected が切り替え中に読んだ値かもしれない。落ち着いた位置が分かったら、それで覚え直す
    public private(set) var provisional: Bool
    private var suspect: Rect?
    private var suspectSince: Date?

    public static let confirm: TimeInterval = 1

    public init(expected: Rect, provisional: Bool = false) {
        self.expected = expected; self.provisional = provisional
    }

    /// Space が切り替わった。それまでに見えたずれは当てにしない
    public mutating func noteSpaceChange(expectedIsProvisional: Bool) {
        suspect = nil; suspectSince = nil
        if expectedIsProvisional { provisional = true }
    }

    public mutating func observe(_ frame: Rect, at now: Date) -> Verdict {
        if !provisional, frame.isClose(to: expected) {
            suspect = nil; suspectSince = nil
            return .inPlace
        }
        guard let suspect, let since = suspectSince, frame.isClose(to: suspect, tolerance: 0.5) else {
            self.suspect = frame; suspectSince = now
            return .unsettled
        }
        guard now.timeIntervalSince(since) >= Self.confirm else { return .unsettled }
        self.suspect = nil; suspectSince = nil
        if provisional {
            expected = frame; provisional = false
            return .inPlace
        }
        return .moved
    }
}
