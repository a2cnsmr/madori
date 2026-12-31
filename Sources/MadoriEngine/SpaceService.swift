import Foundation
import MadoriCore

public enum SpacesStatus: Equatable {
    case ok
    /// 「ディスプレイごとに個別の操作スペース」がオフ（SPEC 5.1、Q9）
    case spansDisplays
    /// 非公開API が使えない（SPEC 9.4）
    case unavailable

    public var message: String? {
        switch self {
        case .ok: nil
        case .spansDisplays: "Spaces に対応するには「ディスプレイごとに個別の操作スペース」をオンにしてください"
        case .unavailable: "Space の情報を取得できません。Space は扱わず、位置とサイズだけ戻します"
        }
    }
}

public enum SpaceService {
    /// 「ディスプレイごとに個別の操作スペース」がオフなら true。
    /// 設定はログアウトまで反映されないので、起動時の値を使う（SPEC 5.1）
    static let spansDisplays: Bool = {
        UserDefaults(suiteName: "com.apple.spaces")?.bool(forKey: "spans-displays") ?? false
    }()

    public static var status: SpacesStatus {
        if spansDisplays { return .spansDisplays }
        if !SkyLight.isAvailable { return .unavailable }
        return .ok
    }

    /// モニターの UUID → Space の一覧
    static func current() -> [String: DisplaySpaces]? {
        guard status == .ok, let raw = SkyLight.managedDisplaySpaces() else { return nil }
        var out: [String: DisplaySpaces] = [:]
        for d in raw {
            guard let uuid = d["Display Identifier"] as? String else { continue }
            let cur = (d["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? UInt64
            let spaces = ((d["Spaces"] as? [[String: Any]]) ?? []).map {
                SpaceSnapshot(id: $0["ManagedSpaceID"] as? UInt64 ?? 0, uuid: $0["uuid"] as? String ?? "",
                              type: $0["type"] as? Int ?? 0)
            }
            out[uuid] = DisplaySpaces(displayUUID: uuid, spaces: spaces, currentID: cur)
        }
        if out.isEmpty { Log.warn("Space の一覧が空でした") }
        return out.isEmpty ? nil : out
    }

    /// Dock の「割り当て先」（bundle ID → "AllSpaces" または Space の uuid）
    static func appBindings() -> [String: String] {
        let raw = UserDefaults(suiteName: "com.apple.spaces")?.dictionary(forKey: "app-bindings") ?? [:]
        var out: [String: String] = [:]
        for (k, v) in raw { if let s = v as? String { out[k.lowercased()] = s } }
        return out
    }
}
