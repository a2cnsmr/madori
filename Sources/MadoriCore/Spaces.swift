import Foundation

/// Space 1つ分の情報（macOS から取得した値）
public struct SpaceSnapshot: Equatable, Sendable {
    public var id: UInt64
    public var uuid: String
    /// 0 = 通常、4 = フルスクリーン用
    public var type: Int
    public init(id: UInt64, uuid: String, type: Int) { self.id = id; self.uuid = uuid; self.type = type }
    public var isNormal: Bool { type == 0 }
}

/// あるモニターの Space の一覧（Mission Control の並び順）と、表示中の Space
public struct DisplaySpaces: Equatable, Sendable {
    public var displayUUID: String
    public var spaces: [SpaceSnapshot]
    public var currentID: UInt64?

    public init(displayUUID: String, spaces: [SpaceSnapshot], currentID: UInt64?) {
        self.displayUUID = displayUUID; self.spaces = spaces; self.currentID = currentID
    }

    public var normalSpaces: [SpaceSnapshot] { spaces.filter(\.isNormal) }

    /// 通常の Space の中で何番目か（1始まり）
    public func normalIndex(of id: UInt64) -> Int? {
        normalSpaces.firstIndex { $0.id == id }.map { $0 + 1 }
    }
}

public enum SpaceResolution: Equatable, Sendable {
    /// Space を気にしない（記録がない）
    case any
    /// この Space に戻す
    case space(id: UInt64, uuid: String)
    /// 保存時と Space の数が違い、uuid でも見つからない。Space は動かさない（SPEC 5.6）
    case unreliable
}

public enum SpaceLogic {
    /// 保存した Space を、今の Space に対応付ける（SPEC 5.6: uuid を主、番号を予備）
    public static func resolve(_ stored: StoredSpace?, storedSpaceCount: Int, current: DisplaySpaces?) -> SpaceResolution {
        guard let stored else { return .any }
        guard let current else { return .unreliable }
        if let s = current.normalSpaces.first(where: { $0.uuid == stored.uuid }) {
            return .space(id: s.id, uuid: s.uuid)
        }
        let normal = current.normalSpaces
        if normal.count == storedSpaceCount, stored.index >= 1, stored.index <= normal.count {
            let s = normal[stored.index - 1]
            return .space(id: s.id, uuid: s.uuid)
        }
        return .unreliable
    }

    /// Ctrl+←/→ を何回押せば目的の Space に着くか（正 = 右、負 = 左）。
    /// Ctrl+矢印はフルスクリーン用の Space も1つとして数えるので、全 Space の並びで数える
    public static func switchSteps(in spaces: DisplaySpaces, to targetID: UInt64) -> Int? {
        guard let cur = spaces.currentID,
              let from = spaces.spaces.firstIndex(where: { $0.id == cur }),
              let to = spaces.spaces.firstIndex(where: { $0.id == targetID }) else { return nil }
        return to - from
    }
}
