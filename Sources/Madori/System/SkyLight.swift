import Foundation
import ApplicationServices

/// 非公開API はこのファイルに閉じ込める（SPEC 9.4）。
/// 使うのは Space 情報の読み取りと、AX 要素とウィンドウ番号の対応付けだけ
enum SkyLight {
    typealias ConnectionID = Int32

    private static let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)

    private static func sym<T>(_ name: String, _: T.Type) -> T? {
        guard let handle, let p = dlsym(handle, name) else { return nil }
        return unsafeBitCast(p, to: T.self)
    }

    private static let mainConnectionID = sym("CGSMainConnectionID", (@convention(c) () -> ConnectionID).self)
    private static let copyManagedDisplaySpaces = sym("CGSCopyManagedDisplaySpaces",
        (@convention(c) (ConnectionID) -> Unmanaged<CFArray>?).self)
    private static let copySpacesForWindows = sym("CGSCopySpacesForWindows",
        (@convention(c) (ConnectionID, Int32, CFArray) -> Unmanaged<CFArray>?).self)

    static var isAvailable: Bool {
        mainConnectionID != nil && copyManagedDisplaySpaces != nil && copySpacesForWindows != nil
    }

    /// モニターごとの Space の一覧（生の辞書）
    static func managedDisplaySpaces() -> [[String: Any]]? {
        guard let cid = mainConnectionID?(), let f = copyManagedDisplaySpaces else { return nil }
        return f(cid)?.takeRetainedValue() as? [[String: Any]]
    }

    /// ウィンドウが属する Space の ID
    static func spaces(forWindow wid: CGWindowID) -> [UInt64] {
        guard let cid = mainConnectionID?(), let f = copySpacesForWindows else { return [] }
        return (f(cid, 0x7, [wid] as CFArray)?.takeRetainedValue() as? [UInt64]) ?? []
    }
}

@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ wid: UnsafeMutablePointer<CGWindowID>) -> AXError
