import Foundation

/// ウィンドウをつかんで運ぶとき（SPEC 5.5）に試す位置。試す順に返す
public enum GrabPoints {
    /// 上端からの距離。上端すれすれはサイズ変更の範囲、下げすぎるとタブやボタンに当たる
    static let yOffsets: [Double] = [6, 12, 4]
    /// 横の位置（幅に対する割合）。中央はボタンや検索欄を置くアプリが多いので後に回す
    static let xFractions: [Double] = [0.85, 0.2, 0.7, 0.92, 0.55, 0.35]
        // タブが並んでいるウィンドウで、すき間を見つけるための細かい位置
        + [0.97, 0.95, 0.89, 0.81, 0.77, 0.73, 0.66, 0.62, 0.58, 0.5, 0.46, 0.42, 0.38, 0.31, 0.27, 0.23, 0.16, 0.12]
    /// 左上の閉じるボタン等を避ける幅
    static let leftInset: Double = 84
    static let rightInset: Double = 12

    public static func candidates(window w: Rect, display d: Rect) -> [CGPoint] {
        yOffsets.flatMap { dy in
            xFractions.map { CGPoint(x: (w.x + w.width * $0).rounded(), y: w.y + dy) }
        }.filter { p in
            p.x >= w.x + leftInset && p.x <= w.x + w.width - rightInset
                // 画面の端で離すと macOS のタイル表示が働くので、端の近くは使わない
                && p.x >= d.x + 20 && p.x <= d.x + d.width - 20
                && p.y >= d.y + 5 && p.y <= d.y + d.height - 20
        }
    }
}
