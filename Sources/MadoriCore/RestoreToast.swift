import Foundation

/// 復元結果のトーストの文言と、出すかどうか（SPEC 5.12）。
/// 既存の集計（「戻した／待機／戻せない」）とは数え方が違うので、トースト専用に数える（SPEC 9.5）
public enum RestoreToast {
    /// 1回の復元の結果を、トーストの数え方で数えたもの
    public struct Tally: Equatable, Sendable {
        /// n: 実際に動かした枚数（元の位置にあったものは含まない）
        public var moved = 0
        /// s: 元の位置にあったので動かさなかった枚数
        public var inPlace = 0
        /// p: 今回、待機リストに入った枚数
        public var queued = 0
        /// 照合できたが、移動に失敗した枚数
        public var failedMatched = 0
        /// 保存してあるが、一致するウィンドウが見つからなかった枚数
        public var notFound = 0
        /// m: 復元を終えた時点の待機リスト全体の件数
        public var pendingTotal = 0

        public init(moved: Int = 0, inPlace: Int = 0, queued: Int = 0, failedMatched: Int = 0,
                    notFound: Int = 0, pendingTotal: Int = 0) {
            self.moved = moved
            self.inPlace = inPlace
            self.queued = queued
            self.failedMatched = failedMatched
            self.notFound = notFound
            self.pendingTotal = pendingTotal
        }

        /// c: 照合できた枚数
        public var matched: Int { moved + inPlace + queued + failedMatched }
        /// k: 戻せなかった枚数（照合できなかったものを含む）
        public var failed: Int { failedMatched + notFound }
    }

    /// トーストを出すかどうかを決めるための、復元のきっかけの分類
    public enum Kind: Sendable {
        /// 手動復元・今すぐ戻す・自動復元（モニター構成の変化・スリープ復帰・アプリの起動）
        case restore
        /// 直前の自動復元の取り消し
        case undo
        /// 待機リストの見直し
        case pendingReview
    }

    public static func shouldShow(_ t: Tally, kind: Kind) -> Bool {
        switch kind {
        case .restore: true
        case .undo: t.matched > 0
        case .pendingReview: t.moved > 0 || t.failed > 0
        }
    }

    /// 表を上から順に見て、最初に当てはまった行で決める（SPEC 5.12）
    public static func message(_ t: Tally) -> String {
        if t.matched == 0 { return "戻せるウィンドウが見つかりませんでした" }
        if t.moved == 0, t.pendingTotal == 0, t.failed == 0 { return "間取りどおりです" }
        var parts: [String] = []
        if t.moved > 0 { parts.append("\(t.moved)枚戻しました") }
        if t.pendingTotal > 0 { parts.append("\(t.pendingTotal)枚は待機中") }
        if t.failed > 0 { parts.append("\(t.failed)枚は戻せませんでした") }
        return parts.joined(separator: "・")
    }
}
