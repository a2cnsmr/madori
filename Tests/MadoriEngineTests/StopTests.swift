import AppKit
import MadoriCore
import Testing
@testable import MadoriEngine

final class TestSettings: LayoutSettings {
    var autoOnDisplayChange = true, autoOnWake = true, autoOnAppLaunch = true, autoSwitchSpaces = true
    func isExcluded(_ bundleID: String) -> Bool { false }
}

/// モニター1台、Space 2つの見本。実際の画面・マウス・キーには触れない
@MainActor
final class FakeDesk {
    static let display = DisplaySnapshot(displayID: 1, uuid: "D", name: "見本", kind: .builtin,
                                         bounds: Rect(x: 0, y: 0, width: 1000, height: 800),
                                         pixelSize: Size(width: 1000, height: 800), scale: 1)
    let engine: LayoutEngine
    let env: Environment
    private(set) var shown: [UInt64] = []
    private(set) var drags = 0
    /// Space の切り替えを始めた時に呼ぶ
    var onShow: () -> Void = {}
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("madori-test-\(UUID().uuidString)")

    /// - Parameter visible: ウィンドウが表示中の Space 1 にあるか。戻し先は、もう一方の Space
    init(windows count: Int, visible: Bool) {
        // 終了済みのアプリとして扱われる番号。AX の操作は、どこにも届かない
        let pid: pid_t = 999_999
        let live = (1...count).map {
            LiveWindow(windowNumber: CGWindowID($0), pid: pid, bundleID: "test.app", appName: "見本", frame: Rect(x: 10, y: 10, width: 300, height: 200),
                       title: "\($0)", ax: visible ? AXUIElementCreateApplication(pid) : nil, spaceIDs: [visible ? 1 : 2], displayUUID: "D")
        }
        let spaces = DisplaySpaces(displayUUID: "D", spaces: [SpaceSnapshot(id: 1, uuid: "A", type: 0), SpaceSnapshot(id: 2, uuid: "B", type: 0)], currentID: 1)
        env = Environment(displays: [Self.display], key: ConfigurationKey.make([Self.display]), spaces: ["D": spaces], spacesStatus: .ok,
                          windows: live, appBindings: [:], dropped: [])
        engine = LayoutEngine(settings: TestSettings(), file: folder.appendingPathComponent("layouts.json"))
        let stored = live.map {
            StoredWindow(bundleID: $0.bundleID, appName: $0.appName, title: $0.title, orderInApp: Int($0.windowNumber) - 1, display: 0,
                         space: visible ? StoredSpace(index: 2, uuid: "B") : StoredSpace(index: 1, uuid: "A"),
                         frame: Rect(x: 50, y: 50, width: 300, height: 200), windowNumber: $0.windowNumber)
        }
        engine.store.upsert(Layout(configurationKey: env.key, displays: [
            StoredDisplay(index: 0, kind: .builtin, size: Size(width: 1000, height: 800), spaceCount: 2, reference: Self.display.reference),
        ], windows: stored))
        engine.restorer.desk = Desk(
            capture: { [env] in env },
            showSpace: { [unowned self] space, _ in shown.append(space); onShow(); await Task.yield(); return false },
            drag: { [unowned self] _, _, _ in drags += 1; return .noGrabPoint },
            cursorLocation: { .zero }, moveCursor: { _ in })
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func fillPending() {
        engine.restorer.restore(layout: engine.store.layouts[0], env: env, trigger: .display)
    }

    func force(allowDrag: Bool = false) async {
        await engine.restorer.forceRestore(Set(engine.restorer.pending.map(\.id)), allowDrag: allowDrag)
    }
}

@Suite @MainActor
struct StopTests {
    @Test func windowsThatCouldNotBeRestoredGoBackToTheList() async {
        let desk = FakeDesk(windows: 2, visible: false)
        desk.fillPending()
        #expect(desk.engine.restorer.pending.count == 2)
        await desk.force()
        #expect(desk.engine.restorer.pending.count == 2)
    }

    @Test(arguments: [false, true])
    func stoppingInTheMiddleLeavesNothingBehind(restarts: Bool) async {
        let desk = FakeDesk(windows: 2, visible: false)
        desk.engine.start()
        defer { desk.engine.stop() }
        desk.fillPending()
        var toasts = 0
        desk.engine.onToast = { _, _ in toasts += 1 }
        desk.onShow = { [unowned desk] in
            guard desk.shown.count == 1 else { return }
            desk.engine.stop()
            if restarts { desk.engine.start() }
        }
        await desk.force()
        #expect(desk.engine.restorer.pending.isEmpty)
        // 2枚目には進まず、元の Space に戻す
        #expect(desk.shown == [2, 1])
        #expect(toasts == 0)
        #expect(desk.engine.restorer.lastResults.prefix(2).allSatisfy { $0.outcome == .cancelled })
    }

    @Test func entriesAddedAfterTheListWasClearedStay() async {
        let desk = FakeDesk(windows: 1, visible: false)
        desk.fillPending()
        desk.onShow = { [unowned desk] in
            guard desk.shown.count == 1 else { return }
            desk.engine.restorer.clearPending(reason: "モニター構成の変化")
            desk.fillPending()
        }
        await desk.force()
        #expect(desk.engine.restorer.pending.count == 1)
    }
}
