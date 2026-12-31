import AppKit
import MadoriCore

/// 保存・復元・待機リスト・取り消し・自動復元・タイル配置をまとめた入口。
/// メニュー、設定画面、ショートカット、結果の見せ方は、使う側のアプリが持つ
@MainActor
public final class LayoutEngine {
    public let store: LayoutStore
    public let restorer: Restorer
    public private(set) var permission: PermissionState = .notGranted
    public private(set) var isRunning = false
    /// 直近の操作の結果。メニューに出す
    public private(set) var lastNotice: (time: Date, text: String)?
    /// 結果を知らせる。引数は文言と、待機中のものがあるか
    public var onToast: ((_ text: String, _ hasPending: Bool) -> Void)?
    /// 待機リスト、権限、復元中かどうかが変わったかもしれない時に呼ぶ
    public var onChange: (() -> Void)?

    private let settings: LayoutSettings
    private let catalog = WindowCatalog()
    private let auto: AutoRestore
    private var permissionTimer: Timer?

    /// - Parameter file: 間取りを保存するファイル
    public init(settings: LayoutSettings, file: URL) {
        self.settings = settings
        store = LayoutStore(url: file)
        restorer = Restorer(catalog: catalog, settings: settings)
        // 権限は自分で持つので、作った後に渡す
        var permitted: () -> Bool = { false }
        auto = AutoRestore(catalog: catalog, store: store, restorer: restorer, settings: settings, isPermitted: { permitted() })
        permitted = { [weak self] in self?.permission == .granted }
        restorer.onToast = { [weak self] in self?.onToast?($0, $1) }
        restorer.onBusyChange = { [weak self] in self?.onChange?() }
        auto.onStateChange = { [weak self] in self?.onChange?() }
    }

    /// 権限を確かめ、自動復元のきっかけを見張り始める
    public func start() {
        guard !isRunning else { return }
        isRunning = true
        Log.info("構成: \(ConfigurationKey.describe(Environment.currentKey()))、Spaces: \(SpaceService.status)")
        auto.start()
        recheckPermission()
        // 許可が得られるまで（または外れたことに気づくため）定期的に確かめる
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.recheckPermission() }
        }
    }

    /// 見張るのをやめ、待機リストを空にする。戻している途中なら、残りをやめて、切り替えた Space を元に戻す
    public func stop() {
        guard isRunning else { return }
        isRunning = false
        auto.stop()
        permissionTimer?.invalidate()
        permissionTimer = nil
        restorer.clearPending(reason: "停止")
        onChange?()
    }

    public func recheckPermission() {
        let p = Permissions.check()
        if p != permission {
            Log.info("権限の状態: \(p)")
            permission = p
            if p == .granted { _ = Environment.capture(catalog: catalog) } // タイトルのキャッシュを温める
        }
        onChange?()
    }

    /// アイコンを動かす間（SPEC 5.14）: 今すぐ戻す（Space を切り替えて）の間と、自動復元の前に構成が落ち着くのを待つ間
    public var isRestoring: Bool { restorer.busy || auto.isAwaitingRestore }

    /// 今のモニターの構成
    public var configurationKey: String { Environment.currentKey() }
    public var currentLayout: Layout? { store.layout(forKey: configurationKey) }

    // MARK: 操作

    /// 保存する。結果はトーストでも知らせる（SPEC 5.2、5.12）
    public func save(_ scope: StoreScope) {
        guard permission == .granted else {
            notify("権限がないため保存できません", toast: "権限がないため保存できません")
            return
        }
        let env = Environment.capture(catalog: catalog)
        if let n = Storer(store: store, settings: settings).run(scope, env: env) {
            notify("\(n) 枚のウィンドウを保存しました（\(ConfigurationKey.describe(env.key))）", toast: "\(n)枚保存しました")
        } else {
            notify("保存できるウィンドウがありませんでした", toast: "保存できるウィンドウがありませんでした")
        }
    }

    /// 間取りどおりに戻す。マウスでつかんで運ぶことはしない（SPEC 5.5）。それが要るものは待機リストに残る
    public func restore() {
        guard permission == .granted else { notify("権限がないため復元できません"); return }
        restore(env: Environment.capture(catalog: catalog))
    }

    func restore(env: Environment) {
        guard let layout = store.layout(forKey: env.key) else { notify("この構成の間取りはまだありません"); return }
        restorer.restore(layout: layout, env: env, trigger: .manual)
        if settings.autoSwitchSpaces, !restorer.pending.isEmpty { force(Set(restorer.pending.map(\.id)), allowDrag: false) }
        onChange?()
    }

    /// アクティブな画面のウィンドウをタイル状に並べる（SPEC 5.15）
    public func tile() {
        let text: String
        if permission != .granted {
            text = "権限がないため並べられません"
        } else if restorer.busy {
            text = "Space を切り替えて戻している間は並べられません"
        } else {
            text = Tiler(catalog: catalog, restorer: restorer, settings: settings).run()
        }
        notify(text, toast: text)
        onChange?()
    }

    public func undo() {
        restorer.undo()
        onChange?()
    }

    /// 待機中のものを、Space を切り替えて今すぐ戻す。モニターが1台の時は、1枚ごとに数秒マウスを占有する
    /// - Parameter ids: nil ならすべて
    public func forcePending(_ ids: Set<UUID>? = nil) {
        force(ids ?? Set(restorer.pending.map(\.id)), allowDrag: true)
    }

    private func force(_ ids: Set<UUID>, allowDrag: Bool) {
        Task {
            await restorer.forceRestore(ids, allowDrag: allowDrag)
            onChange?()
        }
    }

    /// 待機中のものを戻すのをやめる
    /// - Parameter ids: nil ならすべて
    public func cancelPending(_ ids: Set<UUID>? = nil) {
        restorer.cancel(ids ?? Set(restorer.pending.map(\.id)))
        onChange?()
    }

    /// URL などから、名前で操作する
    /// - Returns: 知らない名前なら false
    public func perform(_ action: String, scope: String? = nil) -> Bool {
        let front = NSWorkspace.shared.frontmostApplication.flatMap { $0.processIdentifier == getpid() ? nil : $0 }
        switch action {
        case "store":
            switch scope {
            case "app": if let front { save(.app(pid: front.processIdentifier)) }
            case "window": if let front { save(.window(pid: front.processIdentifier)) }
            default: save(.all)
            }
        case "restore": restore()
        case "tile": tile()
        case "undo": undo()
        case "force-pending": forcePending()
        case "cancel-pending": cancelPending()
        default: return false
        }
        return true
    }

    /// 静かに知らせる（ログと、直近の操作に残す）。toast を渡せばトーストも出す
    private func notify(_ text: String, toast: String? = nil) {
        Log.info(text)
        lastNotice = (Date(), text)
        if let toast { onToast?(toast, false) }
    }
}
