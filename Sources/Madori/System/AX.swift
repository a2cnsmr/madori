import AppKit
import ApplicationServices

/// Accessibility API の薄いラッパー
enum AX {
    static func attr<T>(_ el: AXUIElement, _ name: String) -> T? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success else { return nil }
        return v as? T
    }

    static func windows(pid: pid_t) -> (AXError, [AXUIElement]) {
        let app = AXUIElementCreateApplication(pid)
        var v: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &v)
        return (err, (v as? [AXUIElement]) ?? [])
    }

    static func windowNumber(_ el: AXUIElement) -> CGWindowID? {
        var wid: CGWindowID = 0
        guard _AXUIElementGetWindow(el, &wid) == .success, wid != 0 else { return nil }
        return wid
    }

    static func frame(_ el: AXUIElement) -> CGRect? {
        var pos = CGPoint.zero, size = CGSize.zero
        guard let pv: AXValue = attr(el, kAXPositionAttribute), AXValueGetValue(pv, .cgPoint, &pos),
              let sv: AXValue = attr(el, kAXSizeAttribute), AXValueGetValue(sv, .cgSize, &size) else { return nil }
        return CGRect(origin: pos, size: size)
    }

    static func focusedWindow(pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &v) == .success, let v else { return nil }
        return (v as! AXUIElement)
    }

    /// サイズ → 位置 → サイズ の順で書く（SPEC 9.2）。書き込み後に読み戻した枠を返す
    @discardableResult
    static func setFrame(_ el: AXUIElement, pid: pid_t, to r: CGRect) -> CGRect? {
        // AXEnhancedUserInterface が有効なアプリは位置の書き込みをアニメーション化・無視するので、一時的に切る
        let app = AXUIElementCreateApplication(pid)
        let enhanced: Bool = attr(app, "AXEnhancedUserInterface") ?? false
        if enhanced { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse) }
        defer { if enhanced { AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue) } }

        var size = r.size, pos = r.origin
        let sv = AXValueCreate(.cgSize, &size)!, pv = AXValueCreate(.cgPoint, &pos)!
        AXUIElementSetAttributeValue(el, kAXSizeAttribute as CFString, sv)
        AXUIElementSetAttributeValue(el, kAXPositionAttribute as CFString, pv)
        AXUIElementSetAttributeValue(el, kAXSizeAttribute as CFString, sv)
        return frame(el)
    }

    /// 書き込んで読み戻し、ずれていたら1回だけ再試行する（SPEC 9.2）。意図どおりになれば true
    @discardableResult
    static func setFrameVerified(_ el: AXUIElement, pid: pid_t, to r: CGRect, tolerance: CGFloat = 2) -> Bool {
        func ok(_ f: CGRect?) -> Bool {
            guard let f else { return false }
            return abs(f.minX - r.minX) <= tolerance && abs(f.minY - r.minY) <= tolerance
                && abs(f.width - r.width) <= tolerance && abs(f.height - r.height) <= tolerance
        }
        if ok(setFrame(el, pid: pid, to: r)) { return true }
        usleep(150_000)
        return ok(setFrame(el, pid: pid, to: r))
    }
}
