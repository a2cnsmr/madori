import AppKit
import ApplicationServices
import MadoriCore

/// ウィンドウをマウスでつかんだまま Space を切り替えて、同じモニターの別の Space へ運ぶ（SPEC 5.5）。
/// ほかのモニターへ逃がせない、モニター1台のときに使う。マウスを占有するので、利用者が「今すぐ戻す」を選んだときだけ使う
public enum WindowDragger {
    public enum Failure: Equatable {
        case mouseInUse
        case noGrabPoint
        case switchFailed
        case notMoved

        var text: String {
            switch self {
            case .mouseInUse: "マウスのボタンが押されていた"
            case .noGrabPoint: "つかめる場所がなかった"
            case .switchFailed: "つかんだまま Space を切り替えられなかった"
            case .notMoved: "戻し先の Space に入らなかった"
            }
        }
    }

    /// 1枚につき、実際に押して引いてみる回数の上限（むやみにクリックしない）
    private static let maxPulls = 6

    /// 成功したら nil
    @MainActor
    static func move(_ w: LiveWindow, to spaceID: UInt64, on display: DisplaySnapshot) async -> Failure? {
        guard let ax = w.ax else { return .noGrabPoint }
        guard !CGEventSource.buttonState(.combinedSessionState, button: .left) else { return .mouseInUse }

        // つかむ場所がほかのウィンドウに隠れないよう、手前に出す
        var held: CGPoint?
        var pulls = 0
        // 手前に出るのが遅れることがあるので、つかめなければ出し直してもう一度探す
        for round in 1...3 where held == nil && pulls < maxPulls {
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(w.pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(ax, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(ax, kAXRaiseAction as CFString)
            await sleep(300)
            guard let frame = await settledFrame(of: w.windowNumber) else { return .noGrabPoint }

            var rejected: [String: Int] = [:]
            for p in GrabPoints.candidates(window: frame, display: display.bounds) {
                if let reason = obstacle(at: p, window: w) { rejected[reason, default: 0] += 1; continue }
                pulls += 1
                if let q = await grab(at: p, window: w.windowNumber) { held = q; break }
                rejected["引いても動かない (+\(Int(p.x - frame.x)),+\(Int(p.y - frame.y)))", default: 0] += 1
                if pulls >= maxPulls { break }
            }
            if held == nil {
                let why = rejected.sorted { $0.value > $1.value }.map { "\($0.key)×\($0.value)" }.joined(separator: "、")
                Log.warn("つかめる場所がない（\(round)回目）: \(w.label.forLog) frame=\(frame): \(why)")
            }
        }
        guard var point = held else { return .noGrabPoint }

        // ここから先は、必ずボタンを離してから戻る
        let switched = await switchSpace(to: spaceID, displayUUID: display.uuid)
        point.x += 1
        mouse(.leftMouseDragged, point)
        await sleep(200)
        mouse(.leftMouseUp, point)
        guard switched else { return .switchFailed }

        for _ in 0..<10 {
            await sleep(100)
            if SkyLight.spaces(forWindow: w.windowNumber) == [spaceID] { return nil }
        }
        return .notMoved
    }

    /// 切り替えのアニメーションが終わって位置が動かなくなるのを待ち、その位置を返す
    @MainActor
    static func settledFrame(of wid: CGWindowID) async -> Rect? {
        var last = cgFrame(wid)
        var stable = 0
        for _ in 0..<25 {
            await sleep(100)
            let now = cgFrame(wid)
            stable = now == last ? stable + 1 : 0
            last = now
            if stable >= 3 { break }
        }
        return last
    }

    // MARK: つかむ

    /// 押して少し引き、ウィンドウがついて来たら、つかんだまま今の位置を返す。来なければ離して nil
    @MainActor
    private static func grab(at p: CGPoint, window wid: CGWindowID) async -> CGPoint? {
        guard let before = cgFrame(wid) else { return nil }
        mouse(.mouseMoved, p)
        await sleep(80)
        mouse(.leftMouseDown, p)
        await sleep(80)
        var q = p
        for _ in 0..<5 {
            q.x += 2
            mouse(.leftMouseDragged, q)
            await sleep(20)
        }
        for _ in 0..<10 {
            await sleep(50)
            if let now = cgFrame(wid), abs(now.x - before.x) >= 1 { return q }
        }
        mouse(.leftMouseDragged, p)
        mouse(.leftMouseUp, p)
        await sleep(100)
        return nil
    }

    /// その場所をつかめない理由。一番手前が目的のウィンドウで、ボタンやタブでなければ nil
    private static func obstacle(at p: CGPoint, window w: LiveWindow) -> String? {
        let infos = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        let top = infos.first {
            ($0[kCGWindowAlpha as String] as? Double ?? 1) > 0 && bounds($0)?.contains(p) == true
        }
        let topNumber = top?[kCGWindowNumber as String] as? CGWindowID
        guard topNumber == w.windowNumber else {
            return "\(top?[kCGWindowOwnerName as String] as? String ?? "?") wid=\(topNumber ?? 0) が手前にある"
        }

        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateApplication(w.pid), Float(p.x), Float(p.y), &hit) == .success else {
            return nil   // 要素が分からないアプリは、引いてみて確かめる
        }
        // タブの中の文字などに当たることもあるので、ウィンドウまで親をたどって調べる
        var el = hit
        for _ in 0..<12 {
            guard let e = el, let role: String = AX.attr(e, kAXRoleAttribute), role != kAXWindowRole as String else { break }
            if controlRoles.contains(role) { return role }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(e, kAXParentAttribute as CFString, &parent) == .success, let parent,
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            el = (parent as! AXUIElement)
        }
        return nil
    }

    private static let controlRoles: Set<String> = [
        "AXButton", "AXRadioButton", "AXMenuButton", "AXPopUpButton", "AXCheckBox", "AXTextField", "AXTextArea",
        "AXComboBox", "AXSlider", "AXLink", "AXMenuItem", "AXMenuBarItem", "AXIncrementor", "AXDisclosureTriangle",
    ]

    // MARK: 切り替え

    /// カーソルを動かさずに切り替える（SpaceSwitcher.show はカーソルを画面の中央へ動かすので使えない）
    @MainActor
    private static func switchSpace(to spaceID: UInt64, displayUUID: String) async -> Bool {
        guard let start = SpaceService.current()?[displayUUID],
              let steps = SpaceLogic.switchSteps(in: start, to: spaceID) else { return false }
        for _ in 0..<abs(steps) {
            let before = SpaceService.current()?[displayUUID]?.currentID
            SpaceSwitcher.pressArrow(right: steps > 0)
            var changed = false
            for _ in 0..<20 {
                await sleep(100)
                if SpaceService.current()?[displayUUID]?.currentID != before { changed = true; break }
            }
            guard changed else { return false }
            await sleep(400)
        }
        return SpaceService.current()?[displayUUID]?.currentID == spaceID
    }

    // MARK: 部品

    private static func mouse(_ type: CGEventType, _ p: CGPoint) {
        guard let e = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type,
                              mouseCursorPosition: p, mouseButton: .left) else { return }
        e.flags = []
        e.post(tap: .cghidEventTap)
    }

    private static func cgFrame(_ wid: CGWindowID) -> Rect? {
        let infos = CGWindowListCopyWindowInfo([.optionIncludingWindow], wid) as? [[String: Any]]
        return infos?.first.flatMap(bounds).map { Rect($0) }
    }

    private static func bounds(_ info: [String: Any]) -> CGRect? {
        guard let b = info[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: b as CFDictionary)
    }

    private static func sleep(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
}
