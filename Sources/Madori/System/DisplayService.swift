import AppKit
import CoreGraphics
import MadoriCore

enum DisplayService {
    static func uuid(of id: CGDirectDisplayID) -> String {
        guard let u = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return "" }
        return CFUUIDCreateString(nil, u) as String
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
