import AppKit
import ApplicationServices
import MadoriCore

/// 今開いているウィンドウ1枚分
struct LiveWindow {
    let windowNumber: CGWindowID
    let pid: pid_t
    let bundleID: String
    let appName: String
    /// 画面全体の座標（左上原点）
    var frame: Rect
    var title: String?
    /// 表示中の Space にあるときだけ取れる（SPEC 9.3）
    var ax: AXUIElement?
    var spaceIDs: [UInt64]
    var displayUUID: String

    var isOnVisibleSpace: Bool { ax != nil }
    /// 1つの Space にだけ属しているときの Space ID（すべてのデスクトップ等なら nil）
    var singleSpaceID: UInt64? { spaceIDs.count == 1 ? spaceIDs[0] : nil }

    var label: String {
        if let title, !title.isEmpty { return "\(appName)「\(title)」" }
        return appName
    }
}

/// ウィンドウの列挙。AX（表示中の Space のみ）と CGWindowList（全 Space）を組み合わせる。
/// 表示中でない Space のウィンドウはタイトルが取れないので、見えたときのタイトルを覚えておく
final class WindowCatalog {
    struct Cached { var title: String?; var subrole: String?; var minimized: Bool }
    private var cache: [CGWindowID: Cached] = [:]
    /// 直前の capture で対象から外したウィンドウと理由（保存時にログへ出す。保存できない原因を調べるため）
    private(set) var lastDropped: [String] = []

    /// 画面上にあるウィンドウの番号（手前にあるものから）。
    /// 重なり順になるのは .optionOnScreenOnly のときだけで、capture が使う .optionAll ではならない（実測）
    static func frontToBack() -> [CGWindowID] {
        let infos = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        return infos.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }.compactMap { $0[kCGWindowNumber as String] as? CGWindowID }
    }

    /// - Parameters:
    ///   - spaces: Space の一覧（nil なら Space を扱わない）
    ///   - displays: 今のモニター
    func capture(spaces: [String: DisplaySpaces]?, displays: [DisplaySnapshot]) -> [LiveWindow] {
        let me = getpid()
        var apps: [pid_t: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && app.processIdentifier != me {
            apps[app.processIdentifier] = app
        }

        // 表示中の Space にあるウィンドウ（AX）
        var axByWid: [CGWindowID: AXUIElement] = [:]
        var skip: [CGWindowID: String] = [:]
        // アプリごとの AX の様子（エラー、要素の数、ウィンドウ番号が取れなかった要素の数）
        var axStatus: [pid_t: (error: AXError, elements: Int, noNumber: Int)] = [:]
        for pid in apps.keys {
            let (err, els) = AX.windows(pid: pid)
            var noNumber = 0
            defer { axStatus[pid] = (err, els.count, noNumber) }
            for el in els {
                guard let wid = AX.windowNumber(el) else { noNumber += 1; continue }
                let title: String? = AX.attr(el, kAXTitleAttribute)
                let subrole: String? = AX.attr(el, kAXSubroleAttribute)
                let minimized: Bool = AX.attr(el, kAXMinimizedAttribute) ?? false
                let fullscreen: Bool = AX.attr(el, "AXFullScreen") ?? false
                cache[wid] = Cached(title: title, subrole: subrole, minimized: minimized)
                if minimized || fullscreen || (subrole != nil && subrole != kAXStandardWindowSubrole as String) {
                    skip[wid] = minimized ? "最小化" : fullscreen ? "フルスクリーン" : "サブロールが \(subrole ?? "-")"
                } else {
                    axByWid[wid] = el
                }
            }
        }

        // Space ID → (モニター UUID, 表示中か, 通常の Space か)
        var spaceInfo: [UInt64: (display: String, current: Bool, normal: Bool)] = [:]
        for (uuid, ds) in spaces ?? [:] {
            for s in ds.spaces { spaceInfo[s.id] = (uuid, s.id == ds.currentID, s.isNormal) }
        }

        let infos = (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        var out: [LiveWindow] = []
        var seen = Set<CGWindowID>()
        var dropped: [String] = []
        for w in infos {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let wid = w[kCGWindowNumber as String] as? CGWindowID, wid != 0, !seen.contains(wid),
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, let app = apps[pid] else { continue }
            let b = w[kCGWindowBounds as String] as? [String: CGFloat] ?? [:]
            let frame = Rect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
            guard frame.width >= 60, frame.height >= 60 else { continue }

            func drop(_ reason: String) {
                dropped.append("\(app.localizedName ?? app.bundleIdentifier ?? "?") wid=\(wid) frame=\(frame): \(reason)")
            }
            if let reason = skip[wid] { drop("AX で \(reason)"); continue }

            var spaceIDs: [UInt64] = []
            if spaces != nil {
                spaceIDs = SkyLight.spaces(forWindow: wid)
                guard !spaceIDs.isEmpty else { drop("どの Space にも属していない（補助ウィンドウ）"); continue }
                if spaceIDs.contains(where: { spaceInfo[$0]?.normal == false }) { drop("フルスクリーンの Space にある"); continue }
            }

            let ax = axByWid[wid]
            if ax == nil {
                // AX で見えないウィンドウは、表示中でない Space にあるものだけ対象にする
                // （表示中の Space にあるのに AX で見えないものは、最小化・パネル等）
                guard spaces != nil, spaceIDs.allSatisfy({ spaceInfo[$0]?.current == false }) else {
                    let st = axStatus[pid]
                    drop("表示中の Space にあるのに AX で見えない（spaces=\(spaceIDs)、AX: err=\(st.map { "\($0.error.rawValue)" } ?? "-") 要素=\(st?.elements ?? 0) 番号なし=\(st?.noNumber ?? 0)）")
                    continue
                }
                if let c = cache[wid], c.minimized || (c.subrole != nil && c.subrole != kAXStandardWindowSubrole as String) {
                    drop("表示中でない Space にあり、前に AX で見たときは\(c.minimized ? "最小化" : "サブロールが \(c.subrole ?? "-")")")
                    continue
                }
            }

            let displayUUID: String = {
                if let sid = spaceIDs.first, let d = spaceInfo[sid]?.display,
                   displays.contains(where: { $0.uuid == d }) { return d }
                let i = Coordinates.bestDisplay(for: frame, among: displays.map(\.bounds)) ?? 0
                return displays.isEmpty ? "" : displays[i].uuid
            }()

            seen.insert(wid)
            out.append(LiveWindow(
                windowNumber: wid, pid: pid,
                bundleID: app.bundleIdentifier ?? "",
                appName: app.localizedName ?? app.bundleIdentifier ?? "?",
                frame: frame,
                title: ax.flatMap { AX.attr($0, kAXTitleAttribute) } ?? cache[wid]?.title,
                ax: ax, spaceIDs: spaceIDs, displayUUID: displayUUID))
        }

        // 閉じたウィンドウのキャッシュを捨てる
        let alive = Set(infos.compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
        cache = cache.filter { alive.contains($0.key) }
        lastDropped = dropped
        return out
    }
}
