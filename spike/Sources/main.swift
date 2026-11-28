// Madori Spike — 技術検証用アプリ
// 引数で命令を受け取り、結果を JSON で標準出力に書く。
// アクセシビリティ許可を保つため、命令はできるだけ汎用にして再ビルドを避ける。
//
// 使い方（open 経由で起動して、許可の主体をこのアプリにする）:
//   open -W -n MadoriSpike.app --stdout out.json --args <command> [args...]
//
// commands:
//   status                          権限・Spaces 設定の状態
//   dump                            モニター・Space・ウィンドウ（CG と AX の両方）
//   frame <wid> <x> <y> [<w> <h>]   ウィンドウを全体座標（左上原点）へ動かし、前後の状態を返す
//   key <keycode> [mods]            キー操作を合成する（mods: ctrl,cmd,opt,shift,fn,numpad）
//   warp <x> <y>                    マウスカーソルを全体座標（左上原点）へ動かす
//   watch <seconds>                 Space 切り替え・スリープ復帰・モニター変化を記録する

import AppKit
import ApplicationServices
import CoreGraphics

// MARK: - Private APIs

typealias CGSConnectionID = Int32
let sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
func sym<T>(_ name: String, _: T.Type) -> T? {
    guard let p = dlsym(sky, name) else { return nil }
    return unsafeBitCast(p, to: T.self)
}
let CGSMainConnectionID = sym("CGSMainConnectionID", (@convention(c) () -> CGSConnectionID).self)
let CGSCopyManagedDisplaySpaces = sym("CGSCopyManagedDisplaySpaces", (@convention(c) (CGSConnectionID) -> Unmanaged<CFArray>?).self)
let CGSCopySpacesForWindows = sym("CGSCopySpacesForWindows", (@convention(c) (CGSConnectionID, Int32, CFArray) -> Unmanaged<CFArray>?).self)

@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ wid: UnsafeMutablePointer<CGWindowID>) -> AXError

// MARK: - Helpers

func now() -> String { ISO8601DateFormatter().string(from: Date()) }

func emit(_ obj: Any) {
    let data = try! JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write("\n".data(using: .utf8)!)
}

func rect(_ r: CGRect) -> [String: Int] {
    ["x": Int(r.minX.rounded()), "y": Int(r.minY.rounded()), "w": Int(r.width.rounded()), "h": Int(r.height.rounded())]
}

func displayUUID(_ id: CGDirectDisplayID) -> String {
    guard let u = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return "" }
    return CFUUIDCreateString(nil, u) as String
}

// MARK: - Displays & Spaces

func displays() -> [[String: Any]] {
    NSScreen.screens.map { s in
        let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as! CGDirectDisplayID
        let mode = CGDisplayCopyDisplayMode(id)
        return [
            "name": s.localizedName,
            "displayID": Int(id),
            "uuid": displayUUID(id),
            "builtin": CGDisplayIsBuiltin(id) != 0,
            "main": CGDisplayIsMain(id) != 0,
            "boundsTopLeft": rect(CGDisplayBounds(id)),
            "scale": s.backingScaleFactor,
            "pixels": ["w": mode?.pixelWidth ?? 0, "h": mode?.pixelHeight ?? 0],
        ]
    }
}

struct SpaceRef { let display: String; let index: Int; let uuid: String; let current: Bool; let type: Int }
var spaceMap: [UInt64: SpaceRef] = [:]

func spaces() -> [[String: Any]] {
    spaceMap = [:]
    guard let cid = CGSMainConnectionID?(),
          let arr = CGSCopyManagedDisplaySpaces?(cid)?.takeRetainedValue() as? [[String: Any]] else { return [] }
    return arr.map { d in
        let disp = d["Display Identifier"] as? String ?? "?"
        let cur = (d["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? UInt64
        let list: [[String: Any]] = ((d["Spaces"] as? [[String: Any]]) ?? []).enumerated().map { i, sp in
            let sid = sp["ManagedSpaceID"] as? UInt64 ?? 0
            let ref = SpaceRef(display: disp, index: i + 1, uuid: sp["uuid"] as? String ?? "",
                               current: sid == cur, type: sp["type"] as? Int ?? -1)
            spaceMap[sid] = ref
            return ["id": sid, "index": ref.index, "uuid": ref.uuid, "current": ref.current, "type": ref.type]
        }
        return ["display": disp, "currentSpaceID": cur ?? 0, "spaces": list]
    }
}

func spacesOf(_ wid: CGWindowID) -> [[String: Any]] {
    guard let cid = CGSMainConnectionID?(),
          let r = CGSCopySpacesForWindows?(cid, 0x7, [wid] as CFArray)?.takeRetainedValue() as? [UInt64] else { return [] }
    return r.map { sid in
        if let ref = spaceMap[sid] {
            return ["id": sid, "display": ref.display, "index": ref.index, "current": ref.current]
        }
        return ["id": sid]
    }
}

// MARK: - Windows

func cgWindows() -> [[String: Any]] {
    let infos = (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
    return infos.compactMap { w in
        guard (w[kCGWindowLayer as String] as? Int) == 0 else { return nil }
        let wid = w[kCGWindowNumber as String] as! CGWindowID
        let sp = spacesOf(wid)
        guard !sp.isEmpty else { return nil } // どの Space にも属さない補助ウィンドウは除外
        let pid = w[kCGWindowOwnerPID as String] as? Int32 ?? 0
        let b = w[kCGWindowBounds as String] as? [String: CGFloat] ?? [:]
        return [
            "wid": Int(wid),
            "pid": Int(pid),
            "bundleID": NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "",
            "onscreen": w[kCGWindowIsOnscreen as String] as? Bool ?? false,
            "frame": rect(CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)),
            "spaces": sp,
        ]
    }
}

func axAttr<T>(_ el: AXUIElement, _ name: String) -> T? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success else { return nil }
    return v as? T
}

func axFrame(_ el: AXUIElement) -> CGRect? {
    var pos = CGPoint.zero, size = CGSize.zero
    guard let pv: AXValue = axAttr(el, kAXPositionAttribute), AXValueGetValue(pv, .cgPoint, &pos),
          let sv: AXValue = axAttr(el, kAXSizeAttribute), AXValueGetValue(sv, .cgSize, &size) else { return nil }
    return CGRect(origin: pos, size: size)
}

func axWindows(pid: pid_t) -> (AXError, [(AXUIElement, CGWindowID)]) {
    let app = AXUIElementCreateApplication(pid)
    var v: CFTypeRef?
    let err = AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &v)
    let list = (v as? [AXUIElement]) ?? []
    return (err, list.map { el in
        var wid: CGWindowID = 0
        _ = _AXUIElementGetWindow(el, &wid)
        return (el, wid)
    })
}

func axDump() -> [[String: Any]] {
    NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map { app in
        let (err, wins) = axWindows(pid: app.processIdentifier)
        return [
            "bundleID": app.bundleIdentifier ?? "",
            "pid": Int(app.processIdentifier),
            "axError": Int(err.rawValue),
            "windows": wins.map { el, wid -> [String: Any] in
                [
                    "wid": Int(wid),
                    "title": (axAttr(el, kAXTitleAttribute) as String?) ?? NSNull(),
                    "minimized": (axAttr(el, kAXMinimizedAttribute) as Bool?) ?? NSNull(),
                    "fullscreen": (axAttr(el, "AXFullScreen") as Bool?) ?? NSNull(),
                    "subrole": (axAttr(el, kAXSubroleAttribute) as String?) ?? NSNull(),
                    "frame": axFrame(el).map(rect) ?? NSNull(),
                ]
            },
        ]
    }
}

func findAX(wid: CGWindowID) -> AXUIElement? {
    for app in NSWorkspace.shared.runningApplications {
        for (el, w) in axWindows(pid: app.processIdentifier).1 where w == wid { return el }
    }
    return nil
}

func windowState(_ wid: CGWindowID) -> [String: Any] {
    _ = spaces()
    let cg = cgWindows().first { ($0["wid"] as? Int) == Int(wid) }
    return ["cg": cg ?? NSNull(), "ax": findAX(wid: wid).flatMap(axFrame).map(rect) ?? NSNull()]
}

// MARK: - Commands

func status() -> [String: Any] {
    // 「許可済み」かどうかと、「実際に読めるか」を分けて確かめる（SPEC 3.0）
    let trusted = AXIsProcessTrusted()
    var probe: [String: Any] = [:]
    if let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == "com.apple.finder" }) {
        let (err, wins) = axWindows(pid: app.processIdentifier)
        probe = ["app": "com.apple.finder", "axError": Int(err.rawValue), "windowCount": wins.count]
    }
    let spans = UserDefaults(suiteName: "com.apple.spaces")?.object(forKey: "spans-displays")
    return [
        "time": now(),
        "axTrusted": trusted,
        "axReadProbe": probe,
        "screenCapture": CGPreflightScreenCaptureAccess(),
        "spansDisplays": spans ?? NSNull(),
        "privateSpacesAPI": CGSCopyManagedDisplaySpaces != nil && CGSCopySpacesForWindows != nil,
        "macOS": ProcessInfo.processInfo.operatingSystemVersionString,
    ]
}

func dump() -> [String: Any] {
    let sp = spaces()
    return ["time": now(), "displays": displays(), "spaces": sp, "cgWindows": cgWindows(), "axApps": axDump()]
}

func setFrame(wid: CGWindowID, x: CGFloat, y: CGFloat, w: CGFloat?, h: CGFloat?) -> [String: Any] {
    let before = windowState(wid)
    guard let el = findAX(wid: wid) else {
        return ["error": "AX element not found (window not on a visible Space, or no permission)", "before": before]
    }
    var errs: [Int] = []
    func setSize() {
        guard let w, let h else { return }
        var s = CGSize(width: w, height: h)
        errs.append(Int(AXUIElementSetAttributeValue(el, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &s)!).rawValue))
    }
    var p = CGPoint(x: x, y: y)
    setSize() // サイズ → 位置 → サイズ（SPEC 9.2）
    errs.append(Int(AXUIElementSetAttributeValue(el, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &p)!).rawValue))
    setSize()
    Thread.sleep(forTimeInterval: 0.5)
    return ["time": now(), "wid": Int(wid), "target": ["x": x, "y": y, "w": w.map { $0 as Any } ?? NSNull(), "h": h.map { $0 as Any } ?? NSNull()],
            "axErrors": errs, "before": before, "after": windowState(wid)]
}

func key(code: CGKeyCode, mods: String) -> [String: Any] {
    var flags: CGEventFlags = []
    for m in mods.split(separator: ",") {
        switch m {
        case "ctrl": flags.insert(.maskControl)
        case "cmd": flags.insert(.maskCommand)
        case "opt": flags.insert(.maskAlternate)
        case "shift": flags.insert(.maskShift)
        case "fn": flags.insert(.maskSecondaryFn)
        case "numpad": flags.insert(.maskNumericPad)
        default: break
        }
    }
    let before = spaces()
    let src = CGEventSource(stateID: .hidSystemState)
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)!
        e.flags = flags
        e.post(tap: .cghidEventTap)
    }
    Thread.sleep(forTimeInterval: 1.0)
    return ["time": now(), "keycode": Int(code), "mods": mods, "spacesBefore": before, "spacesAfter": spaces()]
}

func watch(seconds: Double) {
    let nc = NSWorkspace.shared.notificationCenter
    func log(_ event: String) {
        emit(["time": now(), "event": event, "displays": displays(), "spaces": spaces()])
    }
    log("start")
    for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didWakeNotification,
                 NSWorkspace.screensDidWakeNotification, NSWorkspace.willSleepNotification] {
        nc.addObserver(forName: name, object: nil, queue: .main) { _ in log(name.rawValue) }
    }
    NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                           object: nil, queue: .main) { _ in log("didChangeScreenParameters") }
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { log("end"); exit(0) }
    NSApplication.shared.run()
}

// MARK: - Main

_ = NSApplication.shared
let args = Array(CommandLine.arguments.dropFirst())
let f = { (i: Int) -> CGFloat? in i < args.count ? CGFloat(Double(args[i]) ?? .nan) : nil }

switch args.first ?? "status" {
case "status": emit(status())
case "dump": emit(dump())
case "frame":
    guard args.count >= 4, let wid = UInt32(args[1]) else { emit(["error": "usage: frame <wid> <x> <y> [<w> <h>]"]); exit(1) }
    emit(setFrame(wid: wid, x: f(2)!, y: f(3)!, w: f(4), h: f(5)))
case "key":
    guard args.count >= 2, let code = UInt16(args[1]) else { emit(["error": "usage: key <keycode> [mods]"]); exit(1) }
    emit(key(code: code, mods: args.count > 2 ? args[2] : ""))
case "warp":
    guard args.count >= 3 else { emit(["error": "usage: warp <x> <y>"]); exit(1) }
    CGWarpMouseCursorPosition(CGPoint(x: f(1)!, y: f(2)!))
    emit(["time": now(), "warp": [f(1)!, f(2)!]])
case "watch":
    watch(seconds: Double(args.count > 1 ? args[1] : "60") ?? 60)
default:
    emit(["error": "unknown command \(args[0])"])
    exit(1)
}
