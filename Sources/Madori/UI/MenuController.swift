import AppKit
import MadoriCore
import MadoriEngine

/// メニューバーのメニュー（SPEC 7章）
@MainActor
final class MenuController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let app: AppController
    /// 復元中のアイコンのコマ送り（SPEC 5.14）。動いている間だけある
    private var animationTimer: Timer?
    private var animationStep = 0

    init(app: AppController) {
        self.app = app
        super.init()
        statusItem.button?.image = MenuBarIcon.image(attention: false)
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
    }

    /// アイコンの位置（画面座標）。トーストの位置決めに使う（SPEC 9.5）。
    /// ボタンを載せたウィンドウはメニューバーより背が高いことがある（外部モニターで高さ 44、メニューバーは 31）ので、
    /// ウィンドウではなくボタンそのものの位置を返す
    var iconFrame: NSRect? {
        guard let b = statusItem.button, let w = b.window, w.isVisible else { return nil }
        return w.convertToScreen(b.convert(b.bounds, to: nil))
    }

    /// メニューを開く（トーストのクリック）
    func openMenu() {
        statusItem.button?.performClick(nil)
    }

    /// アイコンを今の状態に合わせる。アイコンを変えるのはここと、ここから始めるコマ送りだけ。
    /// 復元中は動かし、それ以外で待機中があるときは丸印で知らせる
    func refreshIcon() {
        if app.engine.isRestoring {
            guard animationTimer == nil else { return }
            animationStep = 0
            showAnimationFrame()
            let t = Timer(timeInterval: RestoreAnimation.frameInterval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.animationStep += 1
                    self?.showAnimationFrame()
                }
            }
            // メニューを開いている間も動かす
            RunLoop.main.add(t, forMode: .common)
            animationTimer = t
            return
        }
        animationTimer?.invalidate()
        animationTimer = nil
        let attention = !app.engine.restorer.pending.isEmpty || app.engine.permission != .granted
        statusItem.button?.image = MenuBarIcon.image(attention: attention)
    }

    private func showAnimationFrame() {
        // 「視差効果を減らす」がオンなら動かさず、枠だけにする
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let visible = reduceMotion ? 0 : RestoreAnimation.visibleTiles(at: animationStep)
        statusItem.button?.image = MenuBarIcon.restoringImage(visibleTiles: visible)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        app.engine.recheckPermission()
        menu.removeAllItems()
        // メニューバーを開いても Madori は前面に出ない（LSUIElement）ので、前面のアプリは作業中のアプリのまま
        let front = NSWorkspace.shared.frontmostApplication.flatMap { $0.processIdentifier == getpid() ? nil : $0 }
        let key = app.engine.configurationKey
        let layout = app.engine.store.layout(forKey: key)
        let permitted = app.engine.permission == .granted

        menu.addItem(item("Madori について", #selector(about)))
        let update = item("アップデートを確認…", #selector(checkForUpdates))
        update.isEnabled = !app.checkingForUpdates
        menu.addItem(update)
        menu.addItem(.separator())

        // 状態（「何もしなかった理由」を必ず出す、SPEC 3.0）
        if let msg = app.engine.permission.message {
            menu.addItem(info("⚠️ " + msg))
            menu.addItem(item("システム設定を開く…", #selector(openPermissionSettings)))
            menu.addItem(item("許可の記録をリセットして付け直す…", #selector(resetPermission)))
        } else {
            let desc = ConfigurationKey.describe(key)
            if let layout {
                let name = layout.name.map { "\($0) / " } ?? ""
                menu.addItem(info("状態: 動作中（間取り: \(name)\(desc)）"))
            } else {
                menu.addItem(info("状態: 動作中（\(desc)）"))
                menu.addItem(info("この構成の間取りはまだありません"))
            }
        }
        if let msg = SpaceService.status.message { menu.addItem(info("⚠️ " + msg)) }
        if let n = app.engine.lastNotice {
            menu.addItem(info("直近の操作（\(n.time.formatted(date: .omitted, time: .shortened))）: \(n.text)"))
        }
        if let s = app.engine.restorer.lastSummary { menu.addItem(info("直近の復元: " + s)) }

        // 待機中（SPEC 5.5）
        let pending = app.engine.restorer.pending
        if !pending.isEmpty {
            let p = NSMenuItem(title: "未復元 \(pending.count)件（Space の切り替え待ち）", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            sub.autoenablesItems = false
            sub.addItem(item("すべて今すぐ戻す（Space を切り替えて）", #selector(forceAll)))
            sub.addItem(item("すべて戻すのをやめる", #selector(cancelAll)))
            sub.addItem(.separator())
            for e in pending {
                let row = NSMenuItem(title: "\(e.label) — \(e.reason.text)", action: nil, keyEquivalent: "")
                let rs = NSMenu()
                rs.autoenablesItems = false
                let now = item("今すぐ戻す（Space を切り替えて）", #selector(forceOne(_:))); now.representedObject = e.id
                let stop = item("戻すのをやめる", #selector(cancelOne(_:))); stop.representedObject = e.id
                rs.addItem(now); rs.addItem(stop)
                row.submenu = rs
                sub.addItem(row)
            }
            p.submenu = sub
            menu.addItem(p)
        }

        // 直近の復元結果（SPEC 5.3: 理由まで見られる）
        if !app.engine.restorer.lastResults.isEmpty {
            let r = NSMenuItem(title: "直近の復元結果", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            sub.autoenablesItems = false
            for e in app.engine.restorer.lastResults.prefix(60) {
                let mark = e.outcome.isSuccess ? "✓" : (e.outcome == .pending(.windowSpaceHidden) || e.outcome == .pending(.targetSpaceHidden) ? "…" : "✗")
                sub.addItem(info("\(mark) \(e.label) — \(e.outcome.text)"))
            }
            sub.addItem(.separator())
            sub.addItem(item("ログを表示", #selector(showLog)))
            r.submenu = sub
            menu.addItem(r)
        }
        menu.addItem(.separator())

        let restore = item("ウィンドウを復元", #selector(restore))
        restore.isEnabled = permitted && layout != nil
        menu.addItem(restore)
        let tile = item("ウィンドウをタイル状に並べる", #selector(tile))
        tile.isEnabled = permitted && !app.engine.restorer.busy
        menu.addItem(tile)
        let undo = item("直前の配置変更を取り消す", #selector(undo))
        undo.isEnabled = permitted && app.engine.restorer.undoAvailable
        menu.addItem(undo)
        let storeAll = item("すべてのウィンドウを保存", #selector(storeAll))
        storeAll.isEnabled = permitted
        menu.addItem(storeAll)
        menu.addItem(.separator())

        let appName = front?.localizedName ?? "アクティブなアプリ"
        let storeApp = item("\(appName) のウィンドウを保存", #selector(storeApp(_:)))
        storeApp.representedObject = front
        storeApp.isEnabled = permitted && front != nil
        menu.addItem(storeApp)
        let storeWin = item("アクティブなウィンドウを保存", #selector(storeWindow(_:)))
        storeWin.representedObject = front
        storeWin.isEnabled = permitted && front != nil
        menu.addItem(storeWin)
        menu.addItem(.separator())

        menu.addItem(item("保存済みの間取りを編集…", #selector(editLayouts)))
        menu.addItem(item("設定…", #selector(openSettings)))
        menu.addItem(.separator())
        menu.addItem(item("終了", #selector(quit), key: "q"))
    }

    // MARK: helpers

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    private func info(_ title: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    // MARK: actions

    @objc private func about() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }
    @objc private func checkForUpdates() { app.checkForUpdates() }
    @objc private func restore() { app.engine.restore() }
    @objc private func tile() { app.engine.tile() }
    @objc private func undo() { app.engine.undo() }
    @objc private func storeAll() { app.engine.save(.all) }
    @objc private func storeApp(_ s: NSMenuItem) {
        guard let a = s.representedObject as? NSRunningApplication else { return }
        app.engine.save(.app(pid: a.processIdentifier))
    }
    @objc private func storeWindow(_ s: NSMenuItem) {
        guard let a = s.representedObject as? NSRunningApplication else { return }
        app.engine.save(.window(pid: a.processIdentifier))
    }
    @objc private func forceAll() { app.engine.forcePending() }
    @objc private func cancelAll() { app.engine.cancelPending() }
    @objc private func forceOne(_ s: NSMenuItem) { if let id = s.representedObject as? UUID { app.engine.forcePending([id]) } }
    @objc private func cancelOne(_ s: NSMenuItem) { if let id = s.representedObject as? UUID { app.engine.cancelPending([id]) } }
    @objc private func showLog() { if let url = Log.url { NSWorkspace.shared.open(url) } }
    @objc private func editLayouts() { app.windows.showLayouts() }
    @objc private func openSettings() { app.windows.showSettings() }
    @objc private func openPermissionSettings() { Permissions.prompt(); Permissions.openSettings() }
    @objc private func resetPermission() { app.resetPermission() }
    @objc private func quit() { NSApp.terminate(nil) }
}
