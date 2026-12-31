import AppKit
import CoreGraphics
import MadoriCore

enum DisplayService {
    static func uuid(of id: CGDirectDisplayID) -> String {
        guard let u = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return "" }
        return CFUUIDCreateString(nil, u) as String
    }

    static func uuid(of screen: NSScreen) -> String? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID).map { uuid(of: $0) }
    }

    /// メニューバーと Dock を除いた領域（画面全体の座標、左上原点）
    static func visibleArea(uuid: String) -> Rect? {
        // AppKit の座標は、先頭の画面の左下が原点
        guard let primary = NSScreen.screens.first,
              let screen = NSScreen.screens.first(where: { self.uuid(of: $0) == uuid }) else { return nil }
        return Coordinates.flipped(Rect(screen.visibleFrame), primaryHeight: primary.frame.height)
    }

    /// 今つながっているモニター（ミラーリングの複製側は除く）
    static func current() -> [DisplaySnapshot] {
        NSScreen.screens.compactMap { s in
            guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return nil }
            if CGDisplayIsInMirrorSet(id) != 0, CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay { return nil }
            let mode = CGDisplayCopyDisplayMode(id)
            return DisplaySnapshot(
                displayID: id,
                uuid: uuid(of: id),
                name: s.localizedName,
                kind: CGDisplayIsBuiltin(id) != 0 ? .builtin : .external,
                bounds: Rect(CGDisplayBounds(id)),
                pixelSize: Size(width: Double(mode?.pixelWidth ?? 0), height: Double(mode?.pixelHeight ?? 0)),
                scale: s.backingScaleFactor
            )
        }
    }
}
