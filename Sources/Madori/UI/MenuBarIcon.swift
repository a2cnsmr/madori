import AppKit

/// メニューバーのアイコン（アプリのアイコンの白黒版）。
/// テンプレート画像にして、ライト／ダークモードの色合わせは macOS に任せる。
/// オレンジの1区画は、ほかの区画より濃く塗って目立たせる
enum MenuBarIcon {
    static func image(attention: Bool) -> NSImage {
        make(description: attention ? "Madori（確認が必要な項目があります）" : "Madori") {
            draw(visibleTiles: tiles.count, attention: attention)
        }
    }

    /// 復元中のコマ（SPEC 5.14）。区画を visibleTiles 個だけ描く。丸印は付けない
    static func restoringImage(visibleTiles: Int) -> NSImage {
        make(description: "Madori（復元中）") { draw(visibleTiles: visibleTiles, attention: false) }
    }

    private static func make(description: String, _ draw: @escaping () -> Void) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            draw()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = description
        return img
    }

    /// 区切られたウィンドウ。復元中に現れる順（左上から時計回り）。
    /// 淡く塗り、目立たせる1区画（アプリのアイコンではオレンジ）だけ濃く塗る
    private static let tiles: [(rect: NSRect, alpha: CGFloat)] = [
        (NSRect(x: 3.3, y: 4.1, width: 3.9, height: 3.1), 0.45),   // 左上
        (NSRect(x: 8.1, y: 4.1, width: 6.6, height: 3.1), 0.45),   // 右上
        (NSRect(x: 12.4, y: 8.1, width: 2.3, height: 3.2), 1),     // 右下の右（目立たせる区画）
        (NSRect(x: 8.1, y: 8.1, width: 3.4, height: 3.2), 0.45),   // 右下の左
        (NSRect(x: 3.3, y: 8.1, width: 3.9, height: 3.2), 0.45),   // 左下
    ]

    private static func draw(visibleTiles: Int, attention: Bool) {
        NSColor.black.setStroke()

        // モニターの枠
        let frame = NSBezierPath(roundedRect: NSRect(x: 1.6, y: 2.4, width: 14.8, height: 10.6), xRadius: 2, yRadius: 2)
        frame.lineWidth = 1.3
        frame.stroke()

        for t in tiles.prefix(visibleTiles) {
            NSColor.black.withAlphaComponent(t.alpha).setFill()
            NSBezierPath(roundedRect: t.rect, xRadius: 0.4, yRadius: 0.4).fill()
        }

        // スタンド
        NSColor.black.setFill()
        let neck = NSBezierPath()
        neck.move(to: NSPoint(x: 7.6, y: 13.0))
        neck.line(to: NSPoint(x: 10.4, y: 13.0))
        neck.line(to: NSPoint(x: 10.9, y: 15.0))
        neck.line(to: NSPoint(x: 7.1, y: 15.0))
        neck.close()
        neck.fill()
        NSBezierPath(roundedRect: NSRect(x: 5.4, y: 14.9, width: 7.2, height: 1.2), xRadius: 0.6, yRadius: 0.6).fill()

        // 待機中や権限の問題があるときは、右上に丸印（周りを抜いて見分けやすくする）
        if attention {
            let c = NSPoint(x: 15.2, y: 3.0)
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: NSRect(x: c.x - 3.2, y: c.y - 3.2, width: 6.4, height: 6.4)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - 2.2, y: c.y - 2.2, width: 4.4, height: 4.4)).fill()
        }
    }
}
