import AppKit
import CoreGraphics
import MadoriCore

/// Space の切り替え（SPEC 5.5）。
/// 「左／右の操作スペースに移動」（Ctrl+←/→）を合成する。fn とテンキーのフラグが要る（技術検証で確認）。
/// 切り替える前に、マウスカーソルを対象のモニターへ動かす
enum SpaceSwitcher {
    private static let left: CGKeyCode = 123
    private static let right: CGKeyCode = 124

    /// 目的の Space を表示する。成功したら true
    @MainActor
    static func show(spaceID: UInt64, on display: DisplaySnapshot) async -> Bool {
        guard let spaces = SpaceService.current()?[display.uuid] else { return false }
        if spaces.currentID == spaceID { return true }
        guard let steps = SpaceLogic.switchSteps(in: spaces, to: spaceID) else { return false }

        let b = display.bounds
        CGWarpMouseCursorPosition(CGPoint(x: b.x + b.width / 2, y: b.y + b.height / 2))
        try? await Task.sleep(for: .milliseconds(150))

        let key = steps > 0 ? right : left
        for _ in 0..<abs(steps) {
            post(key)
            try? await Task.sleep(for: .milliseconds(450))
        }
        // 切り替えが終わるのを待つ
        for _ in 0..<20 {
            if SpaceService.current()?[display.uuid]?.currentID == spaceID { return true }
            try? await Task.sleep(for: .milliseconds(150))
        }
        Log.warn("Space の切り替えに失敗: display=\(display.uuid) target=\(spaceID) steps=\(steps)")
        return false
    }

    /// Ctrl+←/→ を1回押す（カーソルは動かさない）
    static func pressArrow(right toRight: Bool) { post(toRight ? right : left) }

    private static func post(_ code: CGKeyCode) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down) else { continue }
            e.flags = [.maskControl, .maskSecondaryFn, .maskNumericPad]
            e.post(tap: .cghidEventTap)
        }
    }

    static var cursorLocation: CGPoint { CGEvent(source: nil)?.location ?? .zero }

    static func moveCursor(to p: CGPoint) { CGWarpMouseCursorPosition(p) }
}
