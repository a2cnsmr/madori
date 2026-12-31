import AppKit
import MadoriEngine
import MadoriCore

/// アプリ全体のつなぎ役
@MainActor
final class AppController {
    let settings = AppSettings()
    let engine: LayoutEngine
    private var menu: MenuController!
    private var toast: ToastController!
    private(set) var windows: WindowPresenter!
    private let hotKeys = HotKeys()

    init() {
        Log.configure(file: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Madori/madori.log"),
                      subsystem: "dev.madori.app", includesTitles: true)
        engine = LayoutEngine(settings: settings, file: URL.applicationSupportDirectory.appendingPathComponent("Madori/layouts.json"))
    }

    func start() {
        Log.info("Madori 起動（\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")、\(ProcessInfo.processInfo.operatingSystemVersionString)）")
        windows = WindowPresenter(app: self)
        menu = MenuController(app: self)
        toast = ToastController(anchor: { [weak self] in self?.menu.iconFrame },
                                onClick: { [weak self] in self?.menu.openMenu() })
        engine.onToast = { [weak self] text, hasPending in self?.toast.show(text, hasPending: hasPending) }
        engine.onChange = { [weak self] in self?.menu.refreshIcon() }
        engine.start()
        applyHotKeys()
        if engine.permission == .notGranted { Permissions.prompt() }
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

    // MARK: アップデートの確認（SPEC 5.13）

    private(set) var checkingForUpdates = false

    /// メニューから選んだときだけ、GitHub の最新の正式版と比べる（自動では確認しない）。
    /// ダウンロードや更新は自動では行わず、リリースのページを開けるようにする
    func checkForUpdates() {
        guard !checkingForUpdates else { return }
        checkingForUpdates = true
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        Task { @MainActor in
            defer { checkingForUpdates = false }
            let alert = NSAlert()
            do {
                let result = try await UpdateChecker.check(current: current)
                Log.info("アップデートの確認: \(result)")
                switch result {
                case .newer(let latest):
                    alert.messageText = "新しいバージョン \(latest.version) があります"
                    alert.informativeText = "今のバージョンは \(current ?? "?") です。\n\n"
                        + "リリースのページから zip をダウンロードし、Madori を終了してから、"
                        + "アプリケーションフォルダの Madori を置き換えてください。\n\n"
                        + "自分でビルドしている場合は、git pull と ./build_app.sh で更新します（README の「更新」）。"
                    alert.addButton(withTitle: "リリースのページを開く")
                    alert.addButton(withTitle: "閉じる")
                    NSApp.activate()
                    if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(latest.pageURL) }
                    return
                case .upToDate(let latest):
                    alert.messageText = "最新のバージョンです"
                    alert.informativeText = "今のバージョンは \(current ?? "?") です（公開中の最新の正式版は \(latest.version)）。"
                case .noRelease:
                    alert.messageText = "公開中の正式版はまだありません"
                    alert.informativeText = "今のバージョンは \(current ?? "?") です。"
                }
            } catch UpdateCheckError.unknownCurrentVersion {
                Log.warn("アップデートの確認: このアプリのバージョンが分からない")
                alert.alertStyle = .warning
                alert.messageText = "アップデートを確認できませんでした"
                alert.informativeText = "このアプリのバージョンが分かりません。"
            } catch {
                Log.warn("アップデートの確認に失敗: \(error)")
                alert.alertStyle = .warning
                alert.messageText = "アップデートを確認できませんでした"
                alert.informativeText = "GitHub に接続できませんでした。ネットワークの接続を確かめて、もう一度お試しください。"
            }
            alert.addButton(withTitle: "OK")
            NSApp.activate()
            alert.runModal()
        }
    }

    // MARK: 操作

    func applyHotKeys() {
        hotKeys.set(.store, settings.storeHotKey) { [weak self] in self?.engine.save(.all) }
        hotKeys.set(.restore, settings.restoreHotKey) { [weak self] in self?.engine.restore() }
        hotKeys.set(.tile, settings.tileHotKey) { [weak self] in self?.engine.tile() }
    }

    func handle(_ url: URL) {
        guard url.scheme == "madori" else { return }
        let scope = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "scope" }?.value
        Log.info("URL で操作: \(url.absoluteString)")
        if !engine.perform(url.host ?? "", scope: scope) { Log.warn("不明な URL: \(url.absoluteString)") }
    }
}
