import AppKit
import MadoriCore

/// 自動復元のきっかけを見張る（SPEC 5.7）
@MainActor
final class AutoRestore {
    private let catalog: WindowCatalog
    private let store: LayoutStore
    private let restorer: Restorer
    private let settings: AppSettings
    private let isPermitted: () -> Bool

    private var settle: SettleTimer
    private var settleTimer: Timer?
    private var lastStableKey: String
    private var spaceChangeWork: DispatchWorkItem?
    private var launchWatches: [pid_t: Timer] = [:]
    var onStateChange: (() -> Void)?

    init(catalog: WindowCatalog, store: LayoutStore, restorer: Restorer, settings: AppSettings, isPermitted: @escaping () -> Bool) {
        self.catalog = catalog; self.store = store; self.restorer = restorer; self.settings = settings
        self.isPermitted = isPermitted
        self.settle = SettleTimer(quiet: settings.settleQuietSeconds, minAfterWake: settings.settleAfterWakeSeconds)
        self.lastStableKey = Environment.currentKey()
    }

    func start() {
        let ws = NSWorkspace.shared.notificationCenter
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.screenChanged() }
        }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.woke() }
        }
        ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.spaceChanged() }
        }
        ws.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated { if let app { self?.appLaunched(app) } }
        }
        ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            // ウィンドウのタイトルを覚えておくため（表示中でない Space に移ると取れなくなる）
            MainActor.assumeIsolated { self?.refreshCache() }
        }
    }

    // MARK: モニター構成の変化・スリープ復帰

    private func screenChanged() {
        Log.info("モニター構成の変化を検知: \(ConfigurationKey.describe(Environment.currentKey()))")
        settle.noteChange(at: Date())
        restorer.clearPending(reason: "モニター構成の変化")
        scheduleSettle()
    }

    private func woke() {
        Log.info("スリープからの復帰を検知")
        settle.noteWake(at: Date())
        scheduleSettle()
    }

    private func scheduleSettle() {
        settleTimer?.invalidate()
        guard let at = settle.readyAt else { return }
        settleTimer = Timer.scheduledTimer(withTimeInterval: max(0.1, at.timeIntervalSinceNow), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.settled() }
        }
    }

    /// 構成が落ち着いた（最後の変化から一定時間、何も来なくなった）
    private func settled() {
        guard settle.isReady(at: Date()) else { scheduleSettle(); return }
        let woke = settle.wokeSinceReset
        settle.reset()
        let key = Environment.currentKey()
        let changed = key != lastStableKey
        lastStableKey = key
        Log.info("構成が落ち着いた: \(ConfigurationKey.describe(key))（変化: \(changed ? "あり" : "なし")、復帰: \(woke ? "あり" : "なし")）")

        // 構成が同じままの通知の重なり（復帰でもない）なら何もしない
        guard changed || woke else { return }
        let trigger: RestoreTrigger = woke ? .wake : .display
        let enabled = woke ? settings.autoOnWake : settings.autoOnDisplayChange
        guard enabled || (changed && settings.autoOnDisplayChange) else {
            Log.info("自動復元はオフのため実行しない（\(trigger.rawValue)）"); return
        }
        guard isPermitted() else { Log.warn("権限がないため自動復元しない"); return }
        guard let layout = store.layout(forKey: key) else {
            Log.info("この構成の間取りはまだないため自動復元しない"); onStateChange?(); return
        }
        let env = Environment.capture(catalog: catalog)
        guard env.key == key else { Log.warn("復元直前に構成が変わったため中止"); scheduleSettleAgain(); return }
        restorer.takeUndoSnapshot(env: env)
        restorer.restore(layout: layout, env: env, trigger: trigger)
        afterRestore()
    }

    private func scheduleSettleAgain() {
        settle.noteChange(at: Date())
        scheduleSettle()
    }

    // MARK: Space の切り替え

    private func spaceChanged() {
        // 切り替えのアニメーションが終わるのを少し待ってから
        spaceChangeWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isPermitted() else { return }
                self.restorer.reevaluatePending()
                self.onStateChange?()
            }
        }
        spaceChangeWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    // MARK: アプリの起動（SPEC 3.5: ウィンドウが現れてから戻す）

    private func appLaunched(_ app: NSRunningApplication) {
        guard settings.autoOnAppLaunch, let bundle = app.bundleIdentifier, !settings.isExcluded(bundle),
              isPermitted(), let layout = store.layout(forKey: Environment.currentKey()),
              layout.windows.contains(where: { $0.bundleID == bundle }) else { return }
        let pid = app.processIdentifier
        Log.info("アプリの起動を検知: \(bundle)。ウィンドウの出現を \(Int(settings.appLaunchWatchSeconds)) 秒見張る")

        var handled = Set<CGWindowID>()
        let deadline = Date().addingTimeInterval(settings.appLaunchWatchSeconds)
        launchWatches[pid]?.invalidate()
        launchWatches[pid] = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { t.invalidate(); return }
                if Date() > deadline || app.isTerminated {
                    t.invalidate(); self.launchWatches[pid] = nil; return
                }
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
            Task { await restorer.forceRestore(ids); onStateChange?() }
        }
    }

    private func refreshCache() {
        guard isPermitted() else { return }
        _ = Environment.capture(catalog: catalog)
    }
}
