import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: AppController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let c = AppController()
        controller = c
        c.start()
    }

    /// madori://store?scope=all|app|window, madori://restore, madori://tile, madori://undo, madori://force-pending, madori://cancel-pending
    /// ショートカット.app やスクリプトから操作するため
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { controller?.handle(url) }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
