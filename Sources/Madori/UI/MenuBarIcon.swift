import AppKit

/// メニューバーのアイコン（アプリのアイコンの白黒版）。
/// テンプレート画像にして、ライト／ダークモードの色合わせは macOS に任せる。
/// オレンジの1区画は、ほかの区画より濃く塗って目立たせる
enum MenuBarIcon {
    static func image(attention: Bool) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            draw(attention: attention)
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = attention ? "Madori（確認が必要な項目があります）" : "Madori"
        return img
    }

    private static func draw(attention: Bool) {
        NSColor.black.setStroke()

        // モニターの枠
        let frame = NSBezierPath(roundedRect: NSRect(x: 1.6, y: 2.4, width: 14.8, height: 10.6), xRadius: 2, yRadius: 2)
        frame.lineWidth = 1.3
        frame.stroke()

        // 区切られたウィンドウ（淡く塗る）
        NSColor.black.withAlphaComponent(0.45).setFill()
        for r in [
            NSRect(x: 3.3, y: 4.1, width: 3.9, height: 3.1),   // 左上
            NSRect(x: 3.3, y: 8.1, width: 3.9, height: 3.2),   // 左下
            NSRect(x: 8.1, y: 4.1, width: 6.6, height: 3.1),   // 右上
            NSRect(x: 8.1, y: 8.1, width: 3.4, height: 3.2),   // 右下の左
        ] {
            NSBezierPath(roundedRect: r, xRadius: 0.4, yRadius: 0.4).fill()
        }
        // 目立たせる1区画（アプリのアイコンではオレンジ）
        NSColor.black.setFill()
        NSBezierPath(roundedRect: NSRect(x: 12.4, y: 8.1, width: 2.3, height: 3.2), xRadius: 0.4, yRadius: 0.4).fill()

        // スタンド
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
