import CoreGraphics
import MadoriCore

/// 「今すぐ戻す」で使う、画面の読み取りと、Space・マウスの操作
struct Desk {
    var capture: () -> Environment
    var showSpace: @MainActor (UInt64, DisplaySnapshot) async -> Bool = { await SpaceSwitcher.show(spaceID: $0, on: $1) }
    var drag: @MainActor (LiveWindow, UInt64, DisplaySnapshot) async -> WindowDragger.Failure? = {
        await WindowDragger.move($0, to: $1, on: $2)
    }
    var cursorLocation: () -> CGPoint = { SpaceSwitcher.cursorLocation }
    var moveCursor: (CGPoint) -> Void = { SpaceSwitcher.moveCursor(to: $0) }
}
