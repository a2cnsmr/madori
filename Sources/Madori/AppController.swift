import AppKit
import MadoriCore

/// アプリ全体のつなぎ役
@MainActor
final class AppController {
    let settings = AppSettings()
    let store = LayoutStore()
    let catalog = WindowCatalog()
    let restorer: Restorer
    private(set) var permission: PermissionState = .notGranted
    private var auto: AutoRestore!
    private var menu: MenuController!
    private var toast: ToastController!
    private(set) var windows: WindowPresenter!
    private let hotKeys = HotKeys()
    private var permissionTimer: Timer?

    init() {
        restorer = Restorer(catalog: catalog, settings: settings)
    }

    func start() {
        Log.info("Madori 起動（\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")、\(ProcessInfo.processInfo.operatingSystemVersionString)）")
        Log.info("構成: \(ConfigurationKey.describe(Environment.currentKey()))、Spaces: \(SpaceService.status)")
        windows = WindowPresenter(app: self)
        menu = MenuController(app: self)
        toast = ToastController(anchor: { [weak self] in self?.menu.iconFrame },
                                onClick: { [weak self] in self?.menu.openMenu() })
        restorer.onToast = { [weak self] text, hasPending in self?.toast.show(text, hasPending: hasPending) }
        auto = AutoRestore(catalog: catalog, store: store, restorer: restorer, settings: settings,
                           isPermitted: { [weak self] in self?.permission == .granted })
        auto.onStateChange = { [weak self] in self?.menu.refreshIcon() }
        auto.start()
        applyHotKeys()

        recheckPermission()
        if permission == .notGranted { Permissions.prompt() }
        // 許可が得られるまで（または外れたことに気づくため）定期的に確かめる
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.recheckPermission() }
        }
    }

    func recheckPermission() {
        let p = Permissions.check()
        if p != permission {
            Log.info("権限の状態: \(p)")
            permission = p
            if p == .granted { _ = Environment.capture(catalog: catalog) } // タイトルのキャッシュを温める
        }
        menu?.refreshIcon()
    }

    func resetPermission() {
        let a = NSAlert()
        a.messageText = "許可の記録をリセットしますか？"
        a.informativeText = "Madori のアクセシビリティの許可を消してから、システム設定を開きます。一覧で Madori を追加し直し（または「＋」で追加し）、オンにしてください。\n\n一覧から外して付け直すだけでは戻らない場合があるため、この手順を使います。"
        a.addButton(withTitle: "リセットして開く")
        a.addButton(withTitle: "キャンセル")
        NSApp.activate()
        guard a.runModal() == .alertFirstButtonReturn else { return }
        Permissions.resetRecord()
        Permissions.prompt()
        Permissions.openSettings()
    }

    // MARK: 操作

    func store(_ scope: StoreScope) {
        guard permission == .granted else { notify("権限がないため保存できません"); return }
        let env = Environment.capture(catalog: catalog)
        if let n = Storer(store: store, settings: settings).run(scope, env: env) {
            notify("\(n) 枚のウィンドウを保存しました（\(ConfigurationKey.describe(env.key))）")
        } else {
            notify("保存できるウィンドウがありませんでした")
        }
    }

    func restoreNow() {
        guard permission == .granted else { notify("権限がないため復元できません"); return }
        let env = Environment.capture(catalog: catalog)
        guard let layout = store.layout(forKey: env.key) else { notify("この構成の間取りはまだありません"); return }
        restorer.restore(layout: layout, env: env, trigger: .manual)
        if settings.autoSwitchSpaces, !restorer.pending.isEmpty {
            force(Set(restorer.pending.map(\.id)))
        }
        menu.refreshIcon()
    }

    func force(_ ids: Set<UUID>) {
        Task {
            await restorer.forceRestore(ids)
            menu.refreshIcon()
        }
    }

    func applyHotKeys() {
        hotKeys.set(.store, settings.storeHotKey) { [weak self] in self?.store(.all) }
        hotKeys.set(.restore, settings.restoreHotKey) { [weak self] in self?.restoreNow() }
    }

    func handle(_ url: URL) {
        guard url.scheme == "madori" else { return }
        let scope = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "scope" }?.value
        Log.info("URL で操作: \(url.absoluteString)")
        let front = NSWorkspace.shared.frontmostApplication.flatMap { $0.processIdentifier == getpid() ? nil : $0 }
        switch url.host {
        case "store":
            switch scope {
            case "app": if let front { store(.app(pid: front.processIdentifier)) }
            case "window": if let front { store(.window(pid: front.processIdentifier)) }
            default: store(.all)
            }
        case "restore": restoreNow()
        case "undo": restorer.undo()
        case "force-pending": force(Set(restorer.pending.map(\.id)))
        case "cancel-pending": restorer.cancel(Set(restorer.pending.map(\.id)))
        default: Log.warn("不明な URL: \(url.absoluteString)")
        }
        menu.refreshIcon()
    }

    /// 静かに知らせる（ログと、メニューの「直近の操作」に残す）
    private func notify(_ text: String) {
        Log.info(text)
        lastNotice = (Date(), text)
    }
    private(set) var lastNotice: (time: Date, text: String)?
}
