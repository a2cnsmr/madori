import AppKit
import Combine
import MadoriCore

/// 戻し先の Space
enum TargetSpace: Equatable {
    /// 気にしない
    case any
    /// 保存時と Space の構成が違い、どれか分からない（SPEC 5.6）。モニターと位置・サイズだけ戻す
    case unreliable
    /// この uuid の Space（ID は復帰で変わるので、毎回 uuid から引き直す）
    case uuid(String)
}

struct RestoreTarget {
    var frame: Rect          // 画面全体の座標
    var displayUUID: String
    var space: TargetSpace
}

public enum PendingReason: Equatable {
    case windowSpaceHidden   // ウィンドウのある Space が表示されていない
    case targetSpaceHidden   // 戻し先の Space が表示されていない

    public var text: String {
        switch self {
        case .windowSpaceHidden: "ウィンドウのある Space の表示待ち"
        case .targetSpaceHidden: "戻し先の Space の表示待ち"
        }
    }
}

public enum RestoreOutcome: Equatable {
    case restored(alreadyInPlace: Bool, note: String?)
    case pending(PendingReason)
    case notFound
    case rejected(got: Rect?)
    case spaceMismatch
    case closed
    case userMoved
    case cancelled
    case switchFailed
    case noOtherDisplay
    case dragFailed(WindowDragger.Failure)
    case parkFailed
    case rollbackFailed
    case noPermission

    public var text: String {
        switch self {
        case .restored(let already, let note):
            (already ? "元の位置にあった" : "戻した") + (note.map { "（\($0)）" } ?? "")
        case .pending(let r): "待機中（\(r.text)）"
        case .notFound: "一致するウィンドウが見つからない"
        case .rejected: "アプリがサイズ・位置の変更を受け付けなかった"
        case .spaceMismatch: "位置は戻したが、Space に入らなかった"
        case .closed: "ウィンドウが閉じられた"
        case .userMoved: "手で動かされたので戻すのをやめた"
        case .cancelled: "戻すのをやめた"
        case .switchFailed: "Space を切り替えられなかった（待機リストに戻した）"
        case .noOtherDisplay: "モニターが1台のときは、同じモニターの別の Space へ自動では移さない（「今すぐ戻す」で移せる。待機リストに戻した）"
        case .dragFailed(let f): "別の Space へ運べなかった: \(f.text)（待機リストに戻した）"
        case .parkFailed: "ほかのモニターへ一時的に移せなかった（待機リストに戻した）"
        case .rollbackFailed: "一時的にほかのモニターへ移したウィンドウを、元の場所へ戻せなかった"
        case .noPermission: "権限がない"
        }
    }

    public var isSuccess: Bool { if case .restored = self { return true } else { return false } }
}

public struct ResultEntry: Identifiable {
    public let id = UUID()
    let time = Date()
    public let label: WindowLabel
    public let outcome: RestoreOutcome
    let tier: MatchTier?
    /// 戻せなかったが、待機リストに戻した（今すぐ戻す）。トーストでは待機中として数える
    var requeued = false
}

public struct PendingEntry: Identifiable {
    public let id = UUID()
    let windowNumber: CGWindowID
    public let label: WindowLabel
    let target: RestoreTarget
    var watch: FrameWatch
    var enqueuedAt = Date()
    public var reason: PendingReason
    let tier: MatchTier?
}

enum RestoreTrigger: String {
    case manual = "手動"
    case display = "モニター構成の変化"
    case wake = "スリープからの復帰"
    case appLaunch = "アプリの起動"
    case undo = "取り消し"
    case pending = "待機リスト"
    case force = "今すぐ戻す"

    var toastKind: RestoreToast.Kind {
        switch self {
        case .manual, .display, .wake, .appLaunch, .force: .restore
        case .undo: .undo
        case .pending: .pendingReview
        }
    }
}

/// 復元（SPEC 5.3〜5.7）
@MainActor
public final class Restorer: ObservableObject {
    @Published public private(set) var pending: [PendingEntry] = []
    @Published public private(set) var lastResults: [ResultEntry] = []
    @Published public private(set) var lastSummary: String?
    @Published public private(set) var undoAvailable = false
    /// 復元結果のトーストを出す（SPEC 5.12）。引数は文言と、待機中のものがあるか
    var onToast: ((_ text: String, _ hasPending: Bool) -> Void)?

    private let catalog: WindowCatalog
    private let settings: LayoutSettings
    private var undoSnapshot: [CGWindowID: (label: WindowLabel, target: RestoreTarget)] = [:]
    /// 今すぐ戻す（Space を切り替えて）の実行中
    private var lastSpaceChange = Date.distantPast
    /// Space の切り替え後、ウィンドウの座標が落ち着くまでの時間（実測で約1秒）
    private static let slideDuration: TimeInterval = 1.5
    public private(set) var busy = false { didSet { if busy != oldValue { onBusyChange?() } } }
    var onBusyChange: (() -> Void)?

    /// 待機リストを空にするたびに進める。戻している途中で空にされたことに気づくため
    private var pendingGeneration = 0
    /// テストでは、実際の画面・マウス・キーに触れないものに差し替える
    var desk: Desk

    init(catalog: WindowCatalog, settings: LayoutSettings) {
        self.catalog = catalog
        desk = Desk(capture: { Environment.capture(catalog: catalog) })
        self.settings = settings
    }

    // MARK: 間取りからの復元

    /// - Parameter only: 指定したウィンドウだけ戻す（アプリ起動時の自動復元）
    @discardableResult
    func restore(layout: Layout, env: Environment, trigger: RestoreTrigger, only: Set<CGWindowID>? = nil) -> [ResultEntry] {
        let live = env.windows.filter { !settings.isExcluded($0.bundleID) }
        let stored = layout.windows.filter { !settings.isExcluded($0.bundleID) }
        let matches = Matcher.match(stored: stored, live: env.candidates(live))

        var jobs: [(LiveWindow, RestoreTarget, MatchTier?)] = []
        var results: [ResultEntry] = []
        let matchedStored = Set(matches.map(\.storedID))

        for m in matches {
            guard only == nil || only!.contains(m.windowNumber),
                  let w = env.window(m.windowNumber),
                  let sw = stored.first(where: { $0.id == m.storedID }),
                  let target = target(for: sw, in: layout, env: env, bundleID: w.bundleID) else { continue }
            jobs.append((w, target, m.tier))
        }
        if only == nil {
            for sw in stored where !matchedStored.contains(sw.id) {
                // アプリが起動していないものは「見つからない」に数えない（閉じたアプリは起動しない、Q8）
                guard NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == sw.bundleID }) else { continue }
                results.append(ResultEntry(label: label(sw), outcome: .notFound, tier: nil))
            }
        }

        // 同じウィンドウの古い待機は、新しい復元で置き換える
        let wids = Set(jobs.map { $0.0.windowNumber })
        pending.removeAll { wids.contains($0.windowNumber) }

        for (w, t, tier) in jobs {
            results.append(apply(w, t, env: env, tier: tier))
        }
        record(results, trigger: trigger, layout: layout.displayName)
        logDropped(env: env, missing: only == nil ? stored.filter { !matchedStored.contains($0.id) } : [])
        return results
    }

    /// 見つからなかったアプリのウィンドウで、対象から外したものと理由をログに残す（見つからない原因を調べるため）
    private func logDropped(env: Environment, missing: [StoredWindow]) {
        let apps = Set(missing.map(\.appName))
        for d in env.dropped where apps.contains(where: { d.hasPrefix($0 + " wid=") }) {
            Log.info("  x \(d)")
        }
    }

    private func target(for sw: StoredWindow, in layout: Layout, env: Environment, bundleID: String) -> RestoreTarget? {
        guard sw.display < env.displays.count else { return nil }
        let d = env.displays[sw.display]
        let space: TargetSpace
        if env.spaces == nil || env.isAssignedToAllSpaces(bundleID) || sw.space == nil {
            space = .any
        } else {
            let count = sw.display < layout.displays.count ? layout.displays[sw.display].spaceCount : 0
            switch SpaceLogic.resolve(sw.space, storedSpaceCount: count, current: env.spaces?[d.uuid]) {
            case .any: space = .any
            case .unreliable: space = .unreliable
            case .space(_, let uuid): space = .uuid(uuid)
            }
        }
        return RestoreTarget(frame: Coordinates.global(sw.frame, in: d.bounds), displayUUID: d.uuid, space: space)
    }

    // MARK: 1枚を戻す

    /// 今すぐ戻せれば戻し、戻せなければ待機リストに入れる（SPEC 5.5）
    private func apply(_ w: LiveWindow, _ t: RestoreTarget, env: Environment, tier: MatchTier?) -> ResultEntry {
        let outcome = attempt(w, t, env: env)
        if case .pending(let reason) = outcome {
            pending.append(PendingEntry(windowNumber: w.windowNumber, label: w.label, target: t,
                                        watch: FrameWatch(expected: w.frame, provisional: isSliding), reason: reason, tier: tier))
        }
        return ResultEntry(label: w.label, outcome: outcome, tier: tier)
    }

    private func attempt(_ w: LiveWindow, _ t: RestoreTarget, env: Environment) -> RestoreOutcome {
        var targetSpaceID: UInt64?
        var note: String?
        switch t.space {
        case .any: break
        case .unreliable: note = "Space の構成が保存時と違うため、Space は動かしていない"
        case .uuid(let uuid):
            if let loc = env.locateSpace(uuid: uuid), loc.display == t.displayUUID {
                targetSpaceID = loc.id
            } else {
                note = "戻し先の Space が見つからないため、Space は動かしていない"
            }
        }

        let inTargetSpace = targetSpaceID.map { w.spaceIDs.contains($0) } ?? true
        if inTargetSpace, w.frame.isClose(to: t.frame) {
            return .restored(alreadyInPlace: true, note: note)
        }
        guard let ax = w.ax else { return .pending(.windowSpaceHidden) }
        if let sid = targetSpaceID, !inTargetSpace, env.currentSpaceID(onDisplay: t.displayUUID) != sid {
            return .pending(.targetSpaceHidden)
        }

        // 書き込み → 読み戻し → ずれていたら1回だけ再試行（SPEC 5.3、9.2）
        var got = AX.setFrame(ax, pid: w.pid, to: t.frame.cgRect).map(Rect.init)
        if got.map({ !$0.isClose(to: t.frame) }) ?? true {
            usleep(150_000)
            got = AX.setFrame(ax, pid: w.pid, to: t.frame.cgRect).map(Rect.init)
        }
        guard let got, got.isClose(to: t.frame) else { return .rejected(got: got) }

        if let sid = targetSpaceID, !w.spaceIDs.contains(sid) {
            // 別モニターへ移した直後は、所属 Space の更新が少し遅れる
            var ok = false
            for _ in 0..<8 {
                if SkyLight.spaces(forWindow: w.windowNumber).contains(sid) { ok = true; break }
                usleep(100_000)
            }
            if !ok { return .spaceMismatch }
        }
        return .restored(alreadyInPlace: false, note: note)
    }

    // MARK: 待機リスト

    private var isSliding: Bool { Date().timeIntervalSince(lastSpaceChange) < Self.slideDuration }

    /// Space が切り替わった。直前に覚えた位置は、切り替え中に読んだ値かもしれない
    func noteSpaceChange() {
        let now = Date()
        lastSpaceChange = now
        for i in pending.indices {
            pending[i].watch.noteSpaceChange(expectedIsProvisional: now.timeIntervalSince(pending[i].enqueuedAt) < Self.slideDuration)
        }
    }

    /// Space の切り替え等のたびに呼ぶ。両方の Space が表示されていれば戻す
    /// - Returns: 位置が落ち着いておらず、少し後にもう一度見直す必要があるか
    @discardableResult
    func reevaluatePending() -> Bool {
        guard !pending.isEmpty, !busy else { return false }
        var needsRecheck = false
        let env = Environment.capture(catalog: catalog)
        var results: [ResultEntry] = []
        var keep: [PendingEntry] = []
        for var p in pending {
            guard let w = env.window(p.windowNumber) else {
                results.append(ResultEntry(label: p.label, outcome: .closed, tier: p.tier)); continue
            }
            let expected = p.watch.expected
            switch p.watch.observe(w.frame, at: Date()) {
            case .inPlace: break
            case .unsettled:
                needsRecheck = true
                keep.append(p); continue
            case .moved:
                // 待っている間に開発者が動かした → ユーザーの意思を優先する
                Log.info("手で動かされたと判定: \(p.label.forLog) \(expected) → \(w.frame)")
                results.append(ResultEntry(label: p.label, outcome: .userMoved, tier: p.tier)); continue
            }
            let o = attempt(w, p.target, env: env)
            if case .pending(let r) = o {
                p.reason = r; keep.append(p)
            } else {
                results.append(ResultEntry(label: p.label, outcome: o, tier: p.tier))
            }
        }
        pending = keep
        if !results.isEmpty { record(results, trigger: .pending, layout: nil, replace: false) }
        return needsRecheck
    }

    func cancel(_ ids: Set<UUID>) {
        let removed = pending.filter { ids.contains($0.id) }
        pending.removeAll { ids.contains($0.id) }
        // 「戻すのをやめる」は復元ではないので、トーストは出さない（SPEC 5.12）
        record(removed.map { ResultEntry(label: $0.label, outcome: .cancelled, tier: $0.tier) }, trigger: .pending, layout: nil,
               replace: false, toast: false)
    }

    /// 指定したウィンドウを待機リストから外す（タイル配置。SPEC 5.15）
    func cancelPending(windows: Set<CGWindowID>) {
        let ids = Set(pending.filter { windows.contains($0.windowNumber) }.map(\.id))
        if !ids.isEmpty { cancel(ids) }
    }

    /// モニター構成が変わったら待機リストは作り直す（SPEC 5.5）
    func clearPending(reason: String) {
        // 戻している途中のものはリストから外れているので、空でも番号は進める
        pendingGeneration += 1
        guard !pending.isEmpty else { return }
        Log.info("待機リストを破棄（\(reason)）: \(pending.count) 件")
        pending = []
    }

    // MARK: Space を切り替えて今すぐ戻す（SPEC 5.5 の自動切り替え）

    /// - Parameter allowDrag: モニターが1台のとき、ウィンドウをつかんで別の Space へ運んでよいか。
    ///   マウスを占有するので、利用者が「今すぐ戻す」を選んだときだけ true にする
    func forceRestore(_ ids: Set<UUID>, allowDrag: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }

        let entries = pending.filter { ids.contains($0.id) }
        pending.removeAll { ids.contains($0.id) }
        let generation = pendingGeneration
        /// 途中で待機リストが空にされた（停止、モニター構成の変化）
        var isAbandoned: Bool { generation != pendingGeneration }
        let cursor = desk.cursorLocation()
        let start = desk.capture()
        var original: [String: UInt64] = [:]   // 切り替えたモニター → 元の Space
        var results: [ResultEntry] = []
        // 戻せなかったものは待機リストに戻す（SPEC 5.5: 外すのは、戻し終えた・手で動かした・
        // 構成が変わった・閉じられた・やめた、のときだけ）
        var requeue: [PendingEntry] = []
        func fail(_ e: PendingEntry, _ o: RestoreOutcome) {
            results.append(ResultEntry(label: e.label, outcome: o, tier: e.tier, requeued: true))
            requeue.append(e)
        }
        // ほかのモニターへ逃がしたウィンドウ。戻せなかったら、モニターの表示を元の Space に戻したあとで
        // 元の場所へ戻す（先に戻すと、そのとき表示中の別の Space に入ってしまう）
        var parkedWindows: [UUID: (label: WindowLabel, ax: AXUIElement, pid: pid_t, from: Rect)] = [:]

        func show(_ sid: UInt64, on displayUUID: String) async -> Bool {
            guard let d = start.display(uuid: displayUUID) else { return false }
            if original[displayUUID] == nil, let cur = start.currentSpaceID(onDisplay: displayUUID) { original[displayUUID] = cur }
            return await desk.showSpace(sid, d)
        }

        for e in entries {
            // 残りのウィンドウには手を付けない。切り替えた Space と、一時的に移したウィンドウは、この後で元に戻す
            if isAbandoned { requeue.append(e); continue }
            var env = desk.capture()
            guard var w = env.window(e.windowNumber) else {
                results.append(ResultEntry(label: e.label, outcome: .closed, tier: e.tier)); continue
            }
            // 1. ウィンドウのある Space を表示する
            if !w.isOnVisibleSpace {
                guard let sid = w.singleSpaceID, let loc = env.locateSpace(id: sid), await show(sid, on: loc.display) else {
                    fail(e, .switchFailed); continue
                }
                _ = await WindowDragger.settledFrame(of: e.windowNumber)   // 切り替え中の座標を使わない
                env = desk.capture()
                guard let w2 = env.window(e.windowNumber), w2.isOnVisibleSpace else {
                    fail(e, .switchFailed); continue
                }
                w = w2
            }
            // 2. 戻し先の Space を表示する
            if case .uuid(let uuid) = e.target.space, let loc = env.locateSpace(uuid: uuid), loc.display == e.target.displayUUID,
               !w.spaceIDs.contains(loc.id), env.currentSpaceID(onDisplay: loc.display) != loc.id {
                if w.displayUUID == loc.display, env.displays.count == 1 {
                    // 逃がす先がないので、つかんだまま Space を切り替えて運ぶ
                    guard allowDrag, let d = env.display(uuid: loc.display) else { fail(e, .noOtherDisplay); continue }
                    if original[loc.display] == nil { original[loc.display] = env.currentSpaceID(onDisplay: loc.display) }
                    if let failure = await desk.drag(w, loc.id, d) { fail(e, .dragFailed(failure)); continue }
                } else if w.displayUUID == loc.display {
                    // 同じモニターの別 Space へは直接移せない。いったんほかのモニターへ逃がす
                    guard let other = env.displays.first(where: { $0.uuid != loc.display }), let ax = w.ax else {
                        fail(e, .noOtherDisplay); continue
                    }
                    let park = Rect(x: other.bounds.x + 40, y: other.bounds.y + 40, width: w.frame.width, height: w.frame.height)
                    let moved = AX.setFrameVerified(ax, pid: w.pid, to: park.cgRect)
                    // 少しでも動いていれば、元へ戻す対象として覚えておく
                    if moved || AX.frame(ax).map({ !Rect($0).isClose(to: w.frame) }) ?? false {
                        parkedWindows[e.id] = (e.label, ax, w.pid, w.frame)
                    }
                    guard moved else { fail(e, .parkFailed); continue }
                    usleep(200_000)
                }
                guard await show(loc.id, on: loc.display) else {
                    fail(e, .switchFailed); continue
                }
                env = desk.capture()
                guard let w3 = env.window(e.windowNumber) else {
                    results.append(ResultEntry(label: e.label, outcome: .closed, tier: e.tier)); continue
                }
                w = w3
            }
            let o = attempt(w, e.target, env: env)
            if case .pending = o {
                fail(e, .switchFailed)
            } else if o.isSuccess {
                parkedWindows[e.id] = nil   // 戻し先に入ったので、元へ戻す必要はない
                results.append(ResultEntry(label: e.label, outcome: o, tier: e.tier))
            } else {
                fail(e, o)
            }
        }

        // 切り替えたモニターを元の Space に戻す
        for (uuid, sid) in original {
            _ = await show(sid, on: uuid)
        }
        desk.moveCursor(cursor)

        // 逃がしたまま戻せなかったウィンドウを、元の場所（元の Space）へ戻す
        if !parkedWindows.isEmpty { usleep(200_000) }
        for (_, p) in parkedWindows {
            if AX.setFrameVerified(p.ax, pid: p.pid, to: p.from.cgRect) {
                Log.info("一時的に移したウィンドウを元の場所へ戻した: \(p.label.forLog)")
            } else {
                Log.warn("一時的に移したウィンドウを元の場所へ戻せなかった: \(p.label.forLog)")
                results.append(ResultEntry(label: p.label, outcome: .rollbackFailed, tier: nil))
            }
        }

        if isAbandoned {
            // 空にした後のリストに、古いものを書き戻さない
            results.removeAll(where: \.requeued)
            results += requeue.map { ResultEntry(label: $0.label, outcome: .cancelled, tier: $0.tier) }
        } else if !requeue.isEmpty {
            // 待機に戻す。Madori 自身が動かした分は「手で動かした」と誤判定しないよう、今の位置で覚え直す
            let env = desk.capture()
            for var e in requeue {
                guard let w = env.window(e.windowNumber) else { continue }
                // 元の Space へ切り替えた直後は座標が流れているので、落ち着いてから覚え直す
                e.watch = FrameWatch(expected: w.frame, provisional: !original.isEmpty)
                e.enqueuedAt = Date()
                pending.append(e)
            }
        }
        record(results, trigger: .force, layout: nil, replace: false, toast: !isAbandoned)
    }

    // MARK: 取り消し（SPEC 5.7）

    /// 自動復元・タイル配置の前の配置（env）を1回分だけ覚える
    /// - Parameter only: 指定したウィンドウだけ覚える（タイル配置で、並べないウィンドウまで戻さないため）
    func takeUndoSnapshot(env: Environment, only: Set<CGWindowID>? = nil) {
        var snap: [CGWindowID: (WindowLabel, RestoreTarget)] = [:]
        for w in env.windows where only?.contains(w.windowNumber) ?? true {
            let space: TargetSpace = w.singleSpaceID.flatMap { env.spaceUUID(of: $0) }.map { .uuid($0) } ?? .any
            snap[w.windowNumber] = (w.label, RestoreTarget(frame: w.frame, displayUUID: w.displayUUID, space: space))
        }
        undoSnapshot = snap
        undoAvailable = !snap.isEmpty
    }

    func undo() {
        guard !undoSnapshot.isEmpty else { return }
        let env = Environment.capture(catalog: catalog)
        let snap = undoSnapshot
        undoSnapshot = [:]
        undoAvailable = false
        let wids = Set(snap.keys)
        pending.removeAll { wids.contains($0.windowNumber) }
        var results: [ResultEntry] = []
        // すでに退避した位置にあるものは結果に入れないが、トーストでは「元の位置にあった」に数える（SPEC 9.5）
        var alreadyInPlace = 0
        for (wid, s) in snap {
            guard let w = env.window(wid) else { continue }
            if w.frame.isClose(to: s.target.frame), w.displayUUID == s.target.displayUUID { alreadyInPlace += 1; continue }
            results.append(apply(w, s.target, env: env, tier: nil))
        }
        record(results, trigger: .undo, layout: nil, extraInPlace: alreadyInPlace)
    }

    // MARK: 結果の記録

    private func record(_ results: [ResultEntry], trigger: RestoreTrigger, layout: String?, replace: Bool = true,
                        toast: Bool = true, extraInPlace: Int = 0) {
        if replace { lastResults = results } else { lastResults = results + lastResults }
        if lastResults.count > 200 { lastResults = Array(lastResults.prefix(200)) }

        let ok = results.filter(\.outcome.isSuccess).count
        let waiting = results.filter { if case .pending = $0.outcome { true } else { false } }.count
        let failed = results.count - ok - waiting
        if replace || !results.isEmpty {
            lastSummary = "\(trigger.rawValue): 戻した \(ok) / 待機 \(waiting) / 戻せない \(failed)"
        }
        Log.info("復元（\(trigger.rawValue)\(layout.map { "・\($0)" } ?? "")）: 戻した \(ok) / 待機 \(waiting) / 戻せない \(failed)")
        for r in results {
            Log.info("  - \(r.label.forLog): \(r.outcome.text)\(r.tier.map { " [\($0.label)]" } ?? "")")
        }

        guard toast, let onToast else { return }
        var t = toastTally(results)
        t.inPlace += extraInPlace
        guard RestoreToast.shouldShow(t, kind: trigger.toastKind) else { return }
        onToast(RestoreToast.message(t), t.pendingTotal > 0)
    }

    /// トーストの数え方で数え直す（SPEC 5.12、9.5）。既存の集計（lastSummary）とは数え方が違う
    private func toastTally(_ results: [ResultEntry]) -> RestoreToast.Tally {
        var t = RestoreToast.Tally(pendingTotal: pending.count)
        for r in results {
            // 待機リストに戻したものは m に入るので、戻せなかったものとしては数えない（二重に数えない）
            if r.requeued { t.queued += 1; continue }
            switch r.outcome {
            case .restored(let already, _): if already { t.inPlace += 1 } else { t.moved += 1 }
            case .pending: t.queued += 1
            case .notFound: t.notFound += 1
            case .rejected, .spaceMismatch, .switchFailed, .noOtherDisplay, .dragFailed, .parkFailed, .noPermission: t.failedMatched += 1
            // 閉じられた・手で動かされた・やめた、は失敗に数えない。
            // 逃がしたウィンドウを戻せなかった（rollbackFailed）は、同じウィンドウの失敗が別に記録されているので数えない
            case .closed, .userMoved, .cancelled, .rollbackFailed: break
            }
        }
        return t
    }

    private func label(_ sw: StoredWindow) -> WindowLabel { WindowLabel(app: sw.appName, title: sw.title) }
}
