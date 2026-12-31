import CoreGraphics
import Foundation

/// 画面のロックの状態
enum ScreenLock {
    /// 解除されたときに DistributedNotificationCenter に届く通知
    static let unlocked = Notification.Name("com.apple.screenIsUnlocked")

    /// ロック中か。項目はロック中だけ入る。取れなければロックされていないとみなす
    static var isLocked: Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }
}
