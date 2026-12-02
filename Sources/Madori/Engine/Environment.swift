import Foundation
import CoreGraphics
import MadoriCore

/// ある瞬間のモニター・Space・ウィンドウの状態
struct Environment {
    /// 間取りのキーと同じ順に並べたモニター
    let displays: [DisplaySnapshot]
    let key: String
    /// nil なら Space を扱わない
    let spaces: [String: DisplaySpaces]?
    let spacesStatus: SpacesStatus
    let windows: [LiveWindow]
    let appBindings: [String: String]
    /// 対象から外したウィンドウと理由（ログ用）
    let dropped: [String]

    static func capture(catalog: WindowCatalog) -> Environment {
        let displays = ConfigurationKey.ordered(DisplayService.current())
        let spaces = SpaceService.current()
        let status: SpacesStatus = SpaceService.status == .ok && spaces == nil ? .unavailable : SpaceService.status
        let windows = catalog.capture(spaces: spaces, displays: displays)
        return Environment(
            displays: displays,
            key: ConfigurationKey.make(displays),
            spaces: spaces,
            spacesStatus: status,
            windows: windows,
            appBindings: SpaceService.appBindings(),
            dropped: catalog.lastDropped)
    }

    /// 構成だけ（ウィンドウを列挙しない、軽い）
    static func currentKey() -> String {
        ConfigurationKey.make(DisplayService.current())
    }

    func display(uuid: String) -> DisplaySnapshot? { displays.first { $0.uuid == uuid } }
    func displayIndex(uuid: String) -> Int? { displays.firstIndex { $0.uuid == uuid } }
    func window(_ wid: CGWindowID) -> LiveWindow? { windows.first { $0.windowNumber == wid } }

    /// Dock で「すべてのデスクトップ」に割り当てたアプリか（SPEC 5.2）
    func isAssignedToAllSpaces(_ bundleID: String) -> Bool {
        appBindings[bundleID.lowercased()] == "AllSpaces"
    }

    func currentSpaceID(onDisplay uuid: String) -> UInt64? { spaces?[uuid]?.currentID }

    /// Space の uuid → (モニター UUID, Space ID)
    func locateSpace(uuid: String) -> (display: String, id: UInt64)? {
        for (d, ds) in spaces ?? [:] {
            if let s = ds.spaces.first(where: { $0.uuid == uuid }) { return (d, s.id) }
        }
        return nil
    }

    /// Space ID → (モニター UUID, Space)
    func locateSpace(id: UInt64) -> (display: String, space: SpaceSnapshot)? {
        for (d, ds) in spaces ?? [:] {
            if let s = ds.spaces.first(where: { $0.id == id }) { return (d, s) }
        }
        return nil
    }

    func spaceUUID(of id: UInt64) -> String? { locateSpace(id: id)?.space.uuid }

    /// 照合用の候補（順番はウィンドウ番号の小さい順＝作られた順）
    func candidates(_ ws: [LiveWindow]) -> [WindowCandidate] {
        let order = Matcher.assignOrder(windows.map { ($0.bundleID, $0.windowNumber) })
        return ws.map { WindowCandidate(windowNumber: $0.windowNumber, bundleID: $0.bundleID, title: $0.title,
                                        orderInApp: order[$0.windowNumber] ?? 0) }
    }
}
