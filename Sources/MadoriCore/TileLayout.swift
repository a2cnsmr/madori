import Foundation

/// タイル状の配置の計算（SPEC 5.15）
public enum TileLayout {
    /// 1枚の枠の、理想とする縦横比（幅÷高さ）
    static let idealAspect = 4.0 / 3.0

    /// 段ごとの枚数。枠の形が理想の縦横比にいちばん近くなる段数を選ぶ。
    /// 割り切れないときは、上の段を1枚多くする（下の段の枠が広くなり、隙間はできない）
    public static func rows(count: Int, width: Double, height: Double) -> [Int] {
        guard count > 0, width > 0, height > 0 else { return [] }
        func split(_ n: Int) -> [Int] { (0..<n).map { count / n + ($0 < count % n ? 1 : 0) } }
        // 縦横比のずれの、1枚あたりの平均
        func cost(_ rows: [Int]) -> Double {
            let h = height / Double(rows.count)
            return rows.reduce(0) { sum, columns in
                sum + Double(columns) * abs(log(width / Double(columns) / h / idealAspect))
            } / Double(count)
        }
        return (1...count).map(split).min { cost($0) < cost($1) }!
    }

    /// 左上から右へ、次の段へ、の順に枠を返す。枠は隙間なく領域を埋める
    public static func frames(count: Int, in area: Rect) -> [Rect] {
        let rows = rows(count: count, width: area.width, height: area.height)
        // 端の座標を丸めてから引き算し、丸めによる隙間や重なりを作らない
        func edge(_ start: Double, _ length: Double, _ i: Int, _ n: Int) -> Double {
            (start + length * Double(i) / Double(n)).rounded()
        }
        return rows.enumerated().flatMap { r, columns -> [Rect] in
            let top = edge(area.y, area.height, r, rows.count), bottom = edge(area.y, area.height, r + 1, rows.count)
            return (0..<columns).map { c in
                let left = edge(area.x, area.width, c, columns), right = edge(area.x, area.width, c + 1, columns)
                return Rect(x: left, y: top, width: right - left, height: bottom - top)
            }
        }
    }

    /// 枠に収まっているか。枠より小さいのは構わない
    /// （ターミナルのように、文字の大きさ単位でしかサイズを変えられないアプリがある）
    public static func fits(_ window: Rect, in cell: Rect, tolerance: Double = 2) -> Bool {
        window.x >= cell.x - tolerance && window.y >= cell.y - tolerance
            && window.x + window.width <= cell.x + cell.width + tolerance
            && window.y + window.height <= cell.y + cell.height + tolerance
    }

    /// 枠より大きいウィンドウを、領域からはみ出さない位置へ寄せる。領域より大きければ左上を合わせる
    public static func shifted(_ window: Rect, into area: Rect) -> Rect {
        var w = window
        w.x = max(area.x, min(w.x, area.x + area.width - w.width))
        w.y = max(area.y, min(w.y, area.y + area.height - w.height))
        return w
    }

    /// 結果のトーストの文言
    /// - Parameters:
    ///   - placed: 枠に収まった枚数
    ///   - overflowed: 枠に収まらなかった枚数
    public static func message(placed: Int, overflowed: Int) -> String {
        var parts: [String] = []
        if placed > 0 { parts.append("\(placed)枚並べました") }
        if overflowed > 0 { parts.append("\(overflowed)枚は枠に収まりませんでした") }
        return parts.isEmpty ? "並べられるウィンドウがありませんでした" : parts.joined(separator: "・")
    }
}
