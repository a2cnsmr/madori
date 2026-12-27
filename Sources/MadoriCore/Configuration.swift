import Foundation

/// 今つながっているモニター1台分の情報（macOS から取得した値）
public struct DisplaySnapshot: Equatable, Sendable {
    public var displayID: UInt32
    public var uuid: String
    public var name: String
    public var kind: DisplayKind
    /// 画面全体の座標（左上原点、ポイント）
    public var bounds: Rect
    public var pixelSize: Size
    public var scale: Double

    public init(displayID: UInt32, uuid: String, name: String, kind: DisplayKind, bounds: Rect, pixelSize: Size, scale: Double) {
        self.displayID = displayID; self.uuid = uuid; self.name = name; self.kind = kind
        self.bounds = bounds; self.pixelSize = pixelSize; self.scale = scale
    }

    public var reference: DisplayReference {
        DisplayReference(name: name, uuid: uuid, pixelSize: pixelSize, scale: scale)
    }
}

/// 間取りのキー（SPEC 3.1）: 各モニターの「内蔵／外部＋論理解像度」の組み合わせ
public enum ConfigurationKey {
    /// モニターを決まった順に並べる。
    /// 並べ方（左右どちらに置くか）でキーが変わらないよう、まず内蔵／外部と解像度で並べ、
    /// 同じものが複数あるときだけ位置（左から、同じなら上から）で区別する
    public static func ordered(_ displays: [DisplaySnapshot]) -> [DisplaySnapshot] {
        displays.sorted { a, b in
            if a.kind != b.kind { return a.kind == .builtin }
            if a.bounds.width != b.bounds.width { return a.bounds.width > b.bounds.width }
            if a.bounds.height != b.bounds.height { return a.bounds.height > b.bounds.height }
            if a.bounds.x != b.bounds.x { return a.bounds.x < b.bounds.x }
            return a.bounds.y < b.bounds.y
        }
    }

    public static func make(_ displays: [DisplaySnapshot]) -> String {
        ordered(displays).map { "\($0.kind.rawValue):\(Int($0.bounds.width))x\(Int($0.bounds.height))" }
            .joined(separator: "|")
    }

    /// 例: "builtin:2048x1330|external:5120x2160" → "内蔵 2048x1330 ＋ 外部 5120x2160"
    public static func describe(_ key: String) -> String {
        key.split(separator: "|").map { part -> String in
            let p = part.split(separator: ":")
            guard p.count == 2 else { return String(part) }
            let kind = p[0] == "builtin" ? "内蔵" : "外部"
            return "\(kind) \(p[1])"
        }.joined(separator: " ＋ ")
    }
}

public enum Coordinates {
    /// AppKit の座標（左下原点）→ 画面全体の座標（左上原点）
    public static func flipped(_ r: Rect, primaryHeight: Double) -> Rect {
        Rect(x: r.x, y: primaryHeight - r.y - r.height, width: r.width, height: r.height)
    }

    /// 画面全体の座標 → モニター内の座標
    public static func local(_ global: Rect, in display: Rect) -> Rect {
        global.offsetBy(dx: -display.x, dy: -display.y)
    }

    /// モニター内の座標 → 画面全体の座標
    public static func global(_ local: Rect, in display: Rect) -> Rect {
        local.offsetBy(dx: display.x, dy: display.y)
    }

    /// ウィンドウがいちばん多く重なっているモニターの添字
    public static func bestDisplay(for frame: Rect, among displays: [Rect]) -> Int? {
        var best: (Int, Double)?
        for (i, d) in displays.enumerated() {
            let r = frame.cgRect.intersection(d.cgRect)
            let area = r.isNull ? 0 : Double(r.width * r.height)
            if area > (best?.1 ?? 0) { best = (i, area) }
        }
        if let best { return best.0 }
        // どこにも重なっていなければ、中心に最も近いモニター
        let cx = frame.x + frame.width / 2, cy = frame.y + frame.height / 2
        return displays.enumerated().min { a, b in
            dist(cx, cy, a.element) < dist(cx, cy, b.element)
        }?.offset
    }

    private static func dist(_ x: Double, _ y: Double, _ r: Rect) -> Double {
        let dx = x - (r.x + r.width / 2), dy = y - (r.y + r.height / 2)
        return dx * dx + dy * dy
    }
}
