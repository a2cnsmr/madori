import AppKit
import MadoriCore

/// 自動復元のきっかけを見張る（SPEC 5.7）
@MainActor
final class AutoRestore {
    private let catalog: WindowCatalog
    private let store: LayoutStore
    private let restorer: Restorer
    private let settings: LayoutSettings
    private let isPermitted: () -> Bool

    private var settle: SettleTimer
    private var settleTimer: Timer?
    /// 前回落ち着いたときのモニターの指紋（個体と配置まで含む）
    private var lastStableSignature: String
    private var reevaluateWork: DispatchWorkItem?
    /// 待機リストに何かある間だけ、定期的に見直す（前面のアプリのウィンドウを手で動かした場合に気づくため）
    private var pendingPoll: Timer?
    private let pendingPollInterval: TimeInterval = 3
    private var launchWatches: [pid_t: Timer] = [:]
    private var lockGate = LockGate()
    /// ロックが解除されるのを待って、自動復元を保留している
    private var heldByLock = false
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    var onStateChange: (() -> Void)?

    init(catalog: WindowCatalog, store: LayoutStore, restorer: Restorer, settings: LayoutSettings, isPermitted: @escaping () -> Bool) {
        self.catalog = catalog; self.store = store; self.restorer = restorer; self.settings = settings
        self.isPermitted = isPermitted
        self.settle = SettleTimer(quiet: settings.settleQuietSeconds, minAfterWake: settings.settleAfterWakeSeconds)
        self.lastStableSignature = AutoRestoreDecision.signature(DisplayService.current())
    }

    func start() {
        stop()
        // 止めていた間の構成の変化は、自動復元のきっかけにしない
        lastStableSignature = AutoRestoreDecision.signature(DisplayService.current())
        settle.reset()
        lockGate = LockGate()
        pendingPoll = Timer.scheduledTimer(withTimeInterval: pendingPollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                // リストが空なら何もしない（普段の負荷は増えない）
                guard let self, !self.restorer.pending.isEmpty, self.isPermitted(), self.screenIsUsable() else { return }
                let before = self.restorer.pending.count
                let recheck = self.restorer.reevaluatePending()
                if recheck { self.scheduleReevaluate(after: FrameWatch.confirm + 0.1) }
                if self.restorer.pending.count != before { self.onStateChange?() }
            }
        }
        observe(DistributedNotificationCenter.default(), ScreenLock.unlocked) { [weak self] _ in
            MainActor.assumeIsolated { self?.screenUnlocked() }
        }
        let ws = NSWorkspace.shared.notificationCenter
        observe(.default, NSApplication.didChangeScreenParametersNotification) { [weak self] _ in
            MainActor.assumeIsolated { self?.screenChanged() }
        }
        observe(ws, NSWorkspace.didWakeNotification) { [weak self] _ in
            MainActor.assumeIsolated { self?.woke() }
        }
        observe(ws, NSWorkspace.activeSpaceDidChangeNotification) { [weak self] _ in
            MainActor.assumeIsolated { self?.spaceChanged() }
        }
        observe(ws, NSWorkspace.didLaunchApplicationNotification) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { if let app { self?.appLaunched(app) } }
        }
        observe(ws, NSWorkspace.didActivateApplicationNotification) { [weak self] _ in
            // ウィンドウのタイトルを覚えておく（表示中でない Space に移ると取れなくなる）。
            // あわせて待機リストを見直す（ウィンドウを手で動かすと、たいていそのアプリが前面に来る）
            MainActor.assumeIsolated { self?.scheduleReevaluate(after: 0.3) }
        }
    }

    /// 見張るのをやめ、待っている復元も取りやめる
    func stop() {
        observers.forEach { $0.center.removeObserver($0.token) }
        observers = []
        pendingPoll?.invalidate(); pendingPoll = nil
        settleTimer?.invalidate(); settleTimer = nil
        reevaluateWork?.cancel(); reevaluateWork = nil
        launchWatches.values.forEach { $0.invalidate() }
        launchWatches = [:]
        heldByLock = false
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ handler: @escaping @Sendable (Notification) -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main, using: handler)))
    }

    // MARK: 画面のロック

    /// 復元・待機リストの見直しをしてよいか。ロック中と解除の直後は、表示中のウィンドウが見えないので行わない
    private func screenIsUsable() -> Bool {
        let now = Date()
        lockGate.update(locked: ScreenLock.isLocked, at: now)
        return lockGate.isOpen(at: now)
    }

    private func screenUnlocked() {
        lockGate.noteUnlocked(at: Date())
        // 保留中の自動復元は、settled() が見直しを続けているので、ここでは何もしなくてよい
        scheduleReevaluate(after: lockGate.minAfterUnlock + 0.1)
        onStateChange?()
    }

    // MARK: モニター構成の変化・スリープ復帰

    private func screenChanged() {
        Log.info("モニター構成の変化を検知: \(ConfigurationKey.describe(Environment.currentKey()))")
        settle.noteChange(at: Date())
        // 待機リストはここでは捨てない。構成が落ち着いて、本当に変わっていたときだけ作り直す（SPEC 5.5）
        scheduleSettle()
    }

    private func woke() {
        Log.info("スリープからの復帰を検知")
        settle.noteWake(at: Date())
        scheduleSettle()
    }

    /// 構成が落ち着くのを待っていて、今の構成のまま落ち着けば自動復元するか（SPEC 5.14）。
    /// 復元しないと分かっている待ち（間取りがない、設定がオフ、構成が変わっていない等）では false。
    /// 待っている間に構成・設定・間取りが変わることがあるので、覚えずに毎回確かめる
    var isAwaitingRestore: Bool {
        // ロック中はメニューバーが見えないので動かさない
        guard settleTimer != nil, isPermitted(), !ScreenLock.isLocked else { return false }
        let displays = DisplayService.current()
        return store.layout(forKey: ConfigurationKey.make(displays)) != nil
            && AutoRestoreDecision.decide(previous: lastStableSignature, current: AutoRestoreDecision.signature(displays),
                                          woke: settle.wokeSinceReset, autoOnDisplayChange: settings.autoOnDisplayChange,
                                          autoOnWake: settings.autoOnWake).restore
    }

    private func scheduleSettle() {
        settleTimer?.invalidate()
        settleTimer = nil
        defer { onStateChange?() }
        guard let at = settle.readyAt else { return }
        settleTimer = Timer.scheduledTimer(withTimeInterval: max(0.1, at.timeIntervalSinceNow), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.settled() }
        }
    }

    /// 構成が落ち着いた（最後の変化から一定時間、何も来なくなった）
    private func settled() {
        settleTimer = nil
        // どの経路で抜けても、アイコンの動きを止める（待ち直すときは続ける）
        defer { onStateChange?() }
        guard settle.isReady(at: Date()) else { scheduleSettle(); return }
        // ロック中なら、解除されるまで保留する。通知を逃しても気づけるよう、1秒ごとに確かめる
        guard screenIsUsable() else {
            if !heldByLock { Log.info("画面のロック中（または解除の直後）のため、自動復元を保留") }
            heldByLock = true
            settleTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.settled() }
            }
            return
        }
        if heldByLock { Log.info("画面のロックが解除されたため、保留していた自動復元を再開"); heldByLock = false }
        let woke = settle.wokeSinceReset
        settle.reset()
        let displays = DisplayService.current()
        let key = ConfigurationKey.make(displays)
        let signature = AutoRestoreDecision.signature(displays)
        let d = AutoRestoreDecision.decide(previous: lastStableSignature, current: signature, woke: woke,
                                           autoOnDisplayChange: settings.autoOnDisplayChange, autoOnWake: settings.autoOnWake)
        let previousSignature = lastStableSignature
        lastStableSignature = signature
        Log.info("構成が落ち着いた: \(ConfigurationKey.describe(key))（変化: \(d.configurationChanged ? "あり" : "なし")、復帰: \(woke ? "あり" : "なし")）")

        // 構成が変わったら待機リストは作り直す（同じ構成のままなら残す）
        if d.configurationChanged { restorer.clearPending(reason: "モニター構成の変化") }
        guard let t = d.trigger else { scheduleReevaluate(after: 0.3); return }
        let trigger: RestoreTrigger = t == .wake ? .wake : .display
        guard d.restore else {
            Log.info("自動復元はオフのため実行しない（\(trigger.rawValue)）"); onStateChange?(); return
        }
        guard isPermitted() else { Log.warn("権限がないため自動復元しない"); return }
        guard let layout = store.layout(forKey: key) else {
            Log.info("この構成の間取りはまだないため自動復元しない"); onStateChange?(); return
        }
        let env = Environment.capture(catalog: catalog)
        guard AutoRestoreDecision.signature(env.displays) == signature else {
            // 復元の直前に構成が変わった。落ち着くのを待ってやり直す（復帰の扱いも引き継ぐ）
            Log.warn("復元直前に構成が変わったため中止")
            lastStableSignature = previousSignature
            if woke { settle.noteWake(at: Date()) }
            scheduleSettleAgain(); return
        }
        let results = restorer.restore(layout: layout, env: env, trigger: trigger)
        // env は復元の前の配置。1枚も照合できなかったときは、前の取り消しの記録を残す
        if results.contains(where: { $0.outcome != .notFound }) { restorer.takeUndoSnapshot(env: env) }
        afterRestore()
    }

    private func scheduleSettleAgain() {
        settle.noteChange(at: Date())
        scheduleSettle()
    }

    // MARK: Space の切り替え

    private func spaceChanged() {
        restorer.noteSpaceChange()
        // 切り替えのアニメーションが終わるのを少し待ってから
        scheduleReevaluate(after: 0.4)
    }

    /// 待機リストを見直す（SPEC 5.5: Space の切り替え、アプリの切り替え・起動、構成が落ち着いたとき）。
    /// 立て続けに来たきっかけはまとめて1回にする。見直しはウィンドウのタイトルのキャッシュ更新も兼ねる
    private func scheduleReevaluate(after delay: TimeInterval) {
        reevaluateWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                // ロック中は見直さない（見えないウィンドウを「閉じられた」と誤って待機から外してしまう）。解除後に見直す
                guard let self, self.isPermitted(), self.screenIsUsable() else { return }
                if self.restorer.pending.isEmpty {
                    _ = Environment.capture(catalog: self.catalog)
                } else {
                    // 位置が落ち着いていなければ、少し後にもう一度見る
                    if self.restorer.reevaluatePending() { self.scheduleReevaluate(after: FrameWatch.confirm + 0.1) }
                }
                self.onStateChange?()
            }
        }
        reevaluateWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    // MARK: アプリの起動（SPEC 3.5: ウィンドウが現れてから戻す）

    private func appLaunched(_ app: NSRunningApplication) {
        scheduleReevaluate(after: 1.0)
        guard settings.autoOnAppLaunch, let bundle = app.bundleIdentifier, !settings.isExcluded(bundle),
              isPermitted(), let layout = store.layout(forKey: Environment.currentKey()),
              layout.windows.contains(where: { $0.bundleID == bundle }) else { return }
        let pid = app.processIdentifier
        Log.info("アプリの起動を検知: \(bundle)。ウィンドウの出現を \(Int(settings.appLaunchWatchSeconds)) 秒見張る")

        var handled = Set<CGWindowID>()
        var deadline = Date().addingTimeInterval(settings.appLaunchWatchSeconds)
        launchWatches[pid]?.invalidate()
        launchWatches[pid] = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { t.invalidate(); return }
                if Date() > deadline || app.isTerminated {
                    t.invalidate(); self.launchWatches[pid] = nil; return
                }
                // ロック中の時間は、見張る時間に数えない
                guard self.screenIsUsable() else { deadline += t.timeInterval; return }
                let env = Environment.capture(catalog: self.catalog)
                let fresh = Set(env.windows.filter { $0.pid == pid && !handled.contains($0.windowNumber) }.map(\.windowNumber))
                guard !fresh.isEmpty, let layout = self.store.layout(forKey: env.key) else { return }
                // 現れたウィンドウは1回だけ戻す。その後に開発者が動かしたら、もう触らない
                handled.formUnion(fresh)
                self.restorer.restore(layout: layout, env: env, trigger: .appLaunch, only: fresh)
                self.afterRestore()
            }
        }
    }

    private func afterRestore() {
        onStateChange?()
        // 自動切り替えがオンなら、待機中のものを Space を切り替えて戻す（SPEC 5.5）
        if settings.autoSwitchSpaces, !restorer.pending.isEmpty {
            let ids = Set(restorer.pending.map(\.id))
            Task { await restorer.forceRestore(ids, allowDrag: false); onStateChange?() }
        }
    }
}
