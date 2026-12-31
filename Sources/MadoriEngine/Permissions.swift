import AppKit
import ApplicationServices

public enum PermissionState: Equatable {
    case granted
    /// 許可されていない（一覧にない、またはオフ）
    case notGranted
    /// 許可済みに見えるのに、実際には読めない（SPEC 3.0）
    case stale

    public var message: String? {
        switch self {
        case .granted: nil
        case .notGranted: "アクセシビリティの許可がありません。保存・復元は止まっています"
        case .stale: "許可が古くなっている可能性があります。許可の記録をリセットして付け直してください"
        }
    }
}

public enum Permissions {
    static var bundleID: String { Bundle.main.bundleIdentifier ?? "" }

    /// 「許可されているか」だけでなく「実際に読めるか」まで確かめる（SPEC 3.0）
    static func check() -> PermissionState {
        guard AXIsProcessTrusted() else { return .notGranted }
        // ウィンドウを持っていそうなアプリで読めるか試す
        let me = getpid()
        let candidates = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != me
        }
        guard !candidates.isEmpty else { return .granted }
        for app in candidates.prefix(5) {
            let (err, _) = AX.windows(pid: app.processIdentifier)
            if err == .success || err == .noValue { return .granted }
            if err != .apiDisabled { return .granted } // アプリ側の都合のエラーは許可の問題ではない
        }
        return .stale
    }

    /// 初回: システムの許可ダイアログを出し、一覧にこのアプリを載せる
    public static func prompt() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    public static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility")!)
    }

    /// 許可の記録を消す。一覧から外して付け直すだけでは戻らない場合がある（技術検証で確認）
    public static func resetRecord() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", "Accessibility", bundleID]
        do {
            try p.run()
            p.waitUntilExit()
            Log.info("tccutil reset Accessibility \(bundleID) → \(p.terminationStatus)")
        } catch {
            Log.error("tccutil の実行に失敗: \(error)")
        }
    }
}
