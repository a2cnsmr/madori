import Foundation

/// 復元中のアイコンの動き（SPEC 5.14）。
/// 空の枠に区画が1つずつ現れ、そろったら少し止まって、最初に戻る
public enum RestoreAnimation {
    /// 1コマの長さ（秒）
    public static let frameInterval: TimeInterval = 0.2
    /// アイコンの区画の数
    public static let tileCount = 5
    /// 1回分のコマ数（空 → 1〜5枚 → そろったまま3コマ）
    public static let frameCount = 9

    /// step コマ目に見えている区画の数
    public static func visibleTiles(at step: Int) -> Int {
        min(step % frameCount, tileCount)
    }
}
