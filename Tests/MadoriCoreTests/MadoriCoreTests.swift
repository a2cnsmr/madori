import Foundation
import Testing
@testable import MadoriCore

private func display(_ kind: DisplayKind, _ w: Double, _ h: Double, x: Double = 0, y: Double = 0, uuid: String = UUID().uuidString) -> DisplaySnapshot {
    DisplaySnapshot(displayID: 1, uuid: uuid, name: "", kind: kind, bounds: Rect(x: x, y: y, width: w, height: h),
                    pixelSize: Size(width: w, height: h), scale: 1)
}

private func sw(_ bundle: String, _ title: String?, order: Int, wid: UInt32? = nil) -> StoredWindow {
    StoredWindow(bundleID: bundle, appName: bundle, title: title, orderInApp: order, display: 0, space: nil,
                 frame: Rect(x: 0, y: 0, width: 100, height: 100), windowNumber: wid)
}

@Suite struct ConfigurationKeyTests {
    @Test func keyIgnoresArrangement() {
        let left = [display(.builtin, 2048, 1330, x: -2048), display(.external, 5120, 2160)]
        let right = [display(.external, 5120, 2160), display(.builtin, 2048, 1330, x: 5120)]
        #expect(ConfigurationKey.make(left) == "builtin:2048x1330|external:5120x2160")
        #expect(ConfigurationKey.make(left) == ConfigurationKey.make(right))
    }

    @Test func differentMonitorSameResolutionIsSameKey() {
        let office = [display(.builtin, 2048, 1330, uuid: "A"), display(.external, 3840, 2160, uuid: "X")]
        let meeting = [display(.builtin, 2048, 1330, uuid: "A"), display(.external, 3840, 2160, uuid: "Y")]
        #expect(ConfigurationKey.make(office) == ConfigurationKey.make(meeting))
    }

    @Test func identicalDisplaysOrderedLeftToRight() {
        let a = display(.external, 3840, 2160, x: 3840, uuid: "right")
        let b = display(.external, 3840, 2160, x: 0, uuid: "left")
        #expect(ConfigurationKey.ordered([a, b]).map(\.uuid) == ["left", "right"])
    }

    @Test func describe() {
        #expect(ConfigurationKey.describe("builtin:2048x1330|external:5120x2160") == "内蔵 2048x1330 ＋ 外部 5120x2160")
    }
}

@Suite struct CoordinatesTests {
    @Test func roundTrip() {
        let d = Rect(x: -2048, y: 830, width: 2048, height: 1330)
        let g = Rect(x: -1500, y: 1030, width: 600, height: 400)
        let l = Coordinates.local(g, in: d)
        #expect(l == Rect(x: 548, y: 200, width: 600, height: 400))
        #expect(Coordinates.global(l, in: d) == g)
    }

    @Test func bestDisplay() {
        let ds = [Rect(x: -2048, y: 0, width: 2048, height: 1330), Rect(x: 0, y: 0, width: 5120, height: 2160)]
        #expect(Coordinates.bestDisplay(for: Rect(x: -100, y: 10, width: 400, height: 300), among: ds) == 1)
        #expect(Coordinates.bestDisplay(for: Rect(x: -1500, y: 10, width: 400, height: 300), among: ds) == 0)
    }
}

@Suite struct TileLayoutTests {
    @Test func rowsFollowTheShapeOfTheScreen() {
        // 横長の外部モニター（5120x2160 からメニューバーを除いた領域）
        let wide = (1...9).map { TileLayout.rows(count: $0, width: 5120, height: 2130) }
        #expect(wide == [[1], [2], [3], [2, 2], [3, 2], [3, 3], [4, 3], [4, 4], [5, 4]])
        // 内蔵モニター
        let builtin = (1...9).map { TileLayout.rows(count: $0, width: 2048, height: 1285) }
        #expect(builtin == [[1], [2], [2, 1], [2, 2], [3, 2], [3, 3], [4, 3], [3, 3, 2], [3, 3, 3]])
        // 縦置き
        #expect(TileLayout.rows(count: 2, width: 1080, height: 1890) == [1, 1])
        #expect(TileLayout.rows(count: 0, width: 100, height: 100) == [])
    }

    @Test func framesFillTheAreaWithoutGapsOrOverlaps() {
        let area = Rect(x: -2048, y: 875, width: 2047, height: 1285)
        for n in 1...30 {
            let fs = TileLayout.frames(count: n, in: area)
            #expect(fs.count == n)
            #expect(fs.reduce(0) { $0 + $1.width * $1.height } == area.width * area.height)
            #expect(fs.allSatisfy { TileLayout.fits($0, in: area, tolerance: 0) })
            for i in fs.indices { for j in fs.indices where i < j {
                let r = fs[i].cgRect.intersection(fs[j].cgRect)
                #expect(r.isNull || r.width == 0 || r.height == 0)
            } }
        }
    }

    @Test func framesGoLeftToRightThenDown() {
        #expect(TileLayout.frames(count: 3, in: Rect(x: 10, y: 20, width: 1600, height: 1000)) == [
            Rect(x: 10, y: 20, width: 800, height: 500), Rect(x: 810, y: 20, width: 800, height: 500),
            Rect(x: 10, y: 520, width: 1600, height: 500),
        ])
    }

    @Test func fitsAllowsSmallerButNotLarger() {
        let cell = Rect(x: 100, y: 100, width: 500, height: 400)
        #expect(TileLayout.fits(Rect(x: 100, y: 100, width: 493, height: 388), in: cell))
        #expect(!TileLayout.fits(Rect(x: 100, y: 100, width: 640, height: 400), in: cell))
        #expect(!TileLayout.fits(Rect(x: 0, y: 100, width: 300, height: 300), in: cell))
    }

    @Test func shiftedKeepsLargeWindowsOnScreen() {
        let area = Rect(x: 0, y: 45, width: 2048, height: 1285)
        #expect(TileLayout.shifted(Rect(x: 1536, y: 45, width: 800, height: 600), into: area) == Rect(x: 1248, y: 45, width: 800, height: 600))
        #expect(TileLayout.shifted(Rect(x: 10, y: 60, width: 3000, height: 600), into: area).x == 0)
    }

    @Test func message() {
        #expect(TileLayout.message(placed: 4, overflowed: 0) == "4枚並べました")
        #expect(TileLayout.message(placed: 4, overflowed: 1) == "4枚並べました・1枚は枠に収まりませんでした")
        #expect(TileLayout.message(placed: 0, overflowed: 1) == "1枚は枠に収まりませんでした")
        #expect(TileLayout.message(placed: 0, overflowed: 0) == "並べられるウィンドウがありませんでした")
    }

    @Test func flipsAppKitCoordinates() {
        // 内蔵が主画面（高さ 1330、メニューバー 45）。外部はその右に、下端をそろえて置く
        #expect(Coordinates.flipped(Rect(x: 0, y: 0, width: 2048, height: 1285), primaryHeight: 1330)
            == Rect(x: 0, y: 45, width: 2048, height: 1285))
        #expect(Coordinates.flipped(Rect(x: 2048, y: 0, width: 5120, height: 2130), primaryHeight: 1330)
            == Rect(x: 2048, y: -800, width: 5120, height: 2130))
    }
}

@Suite struct MatcherTests {
    @Test func tiers() {
        let stored = [
            sw("chrome", "Gmail - Google Chrome", order: 0, wid: 10),
            sw("chrome", "YouTube - Google Chrome", order: 1),
            sw("chrome", "Docs", order: 2),
            sw("chrome", nil, order: 3),
        ]
        let live = [
            WindowCandidate(windowNumber: 10, bundleID: "chrome", title: "changed", orderInApp: 0),
            WindowCandidate(windowNumber: 21, bundleID: "chrome", title: "YouTube - Google Chrome", orderInApp: 1),
            WindowCandidate(windowNumber: 22, bundleID: "chrome", title: "Docs - Google Chrome", orderInApp: 2),
            WindowCandidate(windowNumber: 23, bundleID: "chrome", title: "something", orderInApp: 3),
        ]
        let m = Matcher.match(stored: stored, live: live)
        let byWid = Dictionary(uniqueKeysWithValues: m.map { ($0.windowNumber, $0.tier) })
        #expect(byWid[10] == .windowNumber)
        #expect(byWid[21] == .exactTitle)
        #expect(byWid[22] == .partialTitle)
        #expect(byWid[23] == .order)
        #expect(m.count == 4)
    }

    @Test func ambiguousTitleFallsBackToOrder() {
        let stored = [sw("t", "Untitled", order: 0), sw("t", "Untitled", order: 1)]
        let live = [WindowCandidate(windowNumber: 5, bundleID: "t", title: "Untitled", orderInApp: 0),
                    WindowCandidate(windowNumber: 6, bundleID: "t", title: "Untitled", orderInApp: 1)]
        let m = Matcher.match(stored: stored, live: live)
        #expect(m.allSatisfy { $0.tier == .order })
        #expect(m.first { $0.storedID == stored[0].id }?.windowNumber == 5)
    }

    @Test func noCrossAppMatch() {
        let m = Matcher.match(stored: [sw("a", "x", order: 0)],
                              live: [WindowCandidate(windowNumber: 1, bundleID: "b", title: "x", orderInApp: 0)])
        #expect(m.isEmpty)
    }

    @Test func extraWindowsLeftUnmatched() {
        let m = Matcher.match(stored: [sw("a", nil, order: 0)],
                              live: [WindowCandidate(windowNumber: 1, bundleID: "a", title: nil, orderInApp: 0),
                                     WindowCandidate(windowNumber: 2, bundleID: "a", title: nil, orderInApp: 1)])
        #expect(m.count == 1 && m[0].windowNumber == 1)
    }

    @Test func assignOrder() {
        let o = Matcher.assignOrder([("a", 30), ("a", 10), ("b", 5), ("a", 20)])
        #expect(o[10] == 0 && o[20] == 1 && o[30] == 2 && o[5] == 0)
    }
}

@Suite struct SpaceLogicTests {
    let spaces = DisplaySpaces(displayUUID: "D", spaces: [
        SpaceSnapshot(id: 184, uuid: "u1", type: 0),
        SpaceSnapshot(id: 300, uuid: "fs", type: 4),
        SpaceSnapshot(id: 175, uuid: "u2", type: 0),
    ], currentID: 184)

    @Test func resolveByUUID() {
        #expect(SpaceLogic.resolve(StoredSpace(index: 1, uuid: "u2"), storedSpaceCount: 5, current: spaces) == .space(id: 175, uuid: "u2"))
    }

    @Test func resolveByIndexWhenCountMatches() {
        #expect(SpaceLogic.resolve(StoredSpace(index: 2, uuid: "gone"), storedSpaceCount: 2, current: spaces) == .space(id: 175, uuid: "u2"))
    }

    @Test func unreliableWhenCountDiffers() {
        #expect(SpaceLogic.resolve(StoredSpace(index: 2, uuid: "gone"), storedSpaceCount: 3, current: spaces) == .unreliable)
    }

    @Test func anyWhenNotRecorded() {
        #expect(SpaceLogic.resolve(nil, storedSpaceCount: 2, current: spaces) == .any)
    }

    @Test func stepsCountFullscreenSpaces() {
        #expect(SpaceLogic.switchSteps(in: spaces, to: 175) == 2)
        var s = spaces; s.currentID = 175
        #expect(SpaceLogic.switchSteps(in: s, to: 184) == -2)
    }

    @Test func normalIndex() {
        #expect(spaces.normalIndex(of: 175) == 2)
        #expect(spaces.normalIndex(of: 300) == nil)
    }
}

@Suite struct LayoutFileTests {
    @Test func roundTripAndUpsert() throws {
        var f = LayoutFile()
        let l = Layout(configurationKey: "builtin:2048x1330", displays: [], windows: [sw("a", "t", order: 0)],
                       storedAt: Date(timeIntervalSince1970: 1_800_000_000))
        f.upsert(l)
        var l2 = l; l2.id = UUID(); l2.windows = []
        f.upsert(l2)
        #expect(f.layouts.count == 1)
        #expect(f.layout(forKey: "builtin:2048x1330")?.windows.isEmpty == true)
        let back = try LayoutFile.decode(try f.encode())
        #expect(back == f)
    }
}

@Suite struct SettleTimerTests {
    @Test func quietPeriod() {
        var t = SettleTimer(quiet: 6, minAfterWake: 10)
        let t0 = Date(timeIntervalSince1970: 0)
        t.noteChange(at: t0)
        #expect(!t.isReady(at: t0.addingTimeInterval(5)))
        t.noteChange(at: t0.addingTimeInterval(5))
        #expect(!t.isReady(at: t0.addingTimeInterval(10)))
        #expect(t.isReady(at: t0.addingTimeInterval(11)))
    }

    @Test func wakeMinimum() {
        var t = SettleTimer(quiet: 6, minAfterWake: 10)
        let t0 = Date(timeIntervalSince1970: 0)
        t.noteWake(at: t0)
        t.noteChange(at: t0.addingTimeInterval(1))
        #expect(!t.isReady(at: t0.addingTimeInterval(8)))
        #expect(t.isReady(at: t0.addingTimeInterval(10)))
        #expect(t.wokeSinceReset)
    }
}

@Suite struct LockGateTests {
    let t0 = Date(timeIntervalSince1970: 0)
    func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    @Test func openWhenNeverLocked() {
        var g = LockGate(minAfterUnlock: 2)
        g.update(locked: false, at: t0)
        #expect(g.isOpen(at: t0))
    }

    @Test func closedWhileLockedAndJustAfterUnlock() {
        var g = LockGate(minAfterUnlock: 2)
        g.update(locked: true, at: t0)
        #expect(!g.isOpen(at: at(1000)))
        // 通知が来なくても、状態の変化から解除に気づく
        g.update(locked: false, at: at(1000))
        #expect(!g.isOpen(at: at(1001)))
        g.update(locked: false, at: at(1002))   // 解除されたままなら、待ち時間は延びない
        #expect(g.isOpen(at: at(1002)))
    }

    @Test func notificationWithoutSeeingTheLock() {
        var g = LockGate(minAfterUnlock: 2)
        g.noteUnlocked(at: t0)
        g.update(locked: false, at: at(1))
        #expect(!g.isOpen(at: at(1)))
        #expect(g.isOpen(at: at(2)))
    }

    /// 復帰後に解除されたあと、もう一度ロックされた場合（2026-12-27 に実測）
    @Test func relocking() {
        var g = LockGate(minAfterUnlock: 2)
        g.noteUnlocked(at: t0)
        g.update(locked: true, at: at(7))
        #expect(!g.isOpen(at: at(10)))
        g.update(locked: false, at: at(42))
        #expect(!g.isOpen(at: at(43)))
        #expect(g.isOpen(at: at(44)))
    }
}

@Suite struct AutoRestoreDecisionTests {
    let builtin = display(.builtin, 2048, 1330, x: -2048, uuid: "B")
    let monitorA = display(.external, 3840, 2160, uuid: "A")
    let monitorB = display(.external, 3840, 2160, uuid: "Z")

    @Test func swappingSameResolutionMonitorIsAChange() {
        let before = AutoRestoreDecision.signature([builtin, monitorA])
        let after = AutoRestoreDecision.signature([builtin, monitorB])
        #expect(ConfigurationKey.make([builtin, monitorA]) == ConfigurationKey.make([builtin, monitorB]))
        let o = AutoRestoreDecision.decide(previous: before, current: after, woke: false, autoOnDisplayChange: true, autoOnWake: true)
        #expect(o == .init(configurationChanged: true, restore: true, trigger: .display))
    }

    @Test func rearrangingIsAChange() {
        var moved = builtin; moved.bounds.x = 3840
        let o = AutoRestoreDecision.decide(previous: AutoRestoreDecision.signature([builtin, monitorA]),
                                           current: AutoRestoreDecision.signature([moved, monitorA]),
                                           woke: false, autoOnDisplayChange: true, autoOnWake: true)
        #expect(o.configurationChanged && o.restore)
    }

    @Test func duplicateNotificationKeepsPending() {
        let s = AutoRestoreDecision.signature([builtin, monitorA])
        let o = AutoRestoreDecision.decide(previous: s, current: s, woke: false, autoOnDisplayChange: true, autoOnWake: true)
        #expect(o == .init(configurationChanged: false, restore: false, trigger: nil))
    }

    @Test func wakeWithoutChangeRestoresButKeepsPending() {
        let s = AutoRestoreDecision.signature([builtin, monitorA])
        let o = AutoRestoreDecision.decide(previous: s, current: s, woke: true, autoOnDisplayChange: true, autoOnWake: true)
        #expect(o == .init(configurationChanged: false, restore: true, trigger: .wake))
    }

    @Test func settingsOff() {
        let s1 = AutoRestoreDecision.signature([builtin]), s2 = AutoRestoreDecision.signature([builtin, monitorA])
        #expect(!AutoRestoreDecision.decide(previous: s1, current: s2, woke: false, autoOnDisplayChange: false, autoOnWake: true).restore)
        #expect(AutoRestoreDecision.decide(previous: s1, current: s2, woke: false, autoOnDisplayChange: false, autoOnWake: true).configurationChanged)
        #expect(!AutoRestoreDecision.decide(previous: s2, current: s2, woke: true, autoOnDisplayChange: true, autoOnWake: false).restore)
        // 復帰と構成の変化が重なれば、どちらかがオンなら復元する
        #expect(AutoRestoreDecision.decide(previous: s1, current: s2, woke: true, autoOnDisplayChange: true, autoOnWake: false).restore)
    }
}

@Suite struct RestoreAnimationTests {
    @Test func buildsUpHoldsAndLoops() {
        let shown = (0..<10).map(RestoreAnimation.visibleTiles(at:))
        #expect(shown == [0, 1, 2, 3, 4, 5, 5, 5, 5, 0])
    }
}

@Suite struct RestoreToastTests {
    typealias T = RestoreToast.Tally

    @Test func nothingMatched() {
        #expect(RestoreToast.message(T()) == "戻せるウィンドウが見つかりませんでした")
        // 照合できなかったもの・以前からの待機があっても、照合ゼロなら同じ
        #expect(RestoreToast.message(T(notFound: 2, pendingTotal: 3)) == "戻せるウィンドウが見つかりませんでした")
    }

    @Test func allInPlace() {
        #expect(RestoreToast.message(T(inPlace: 4)) == "間取りどおりです")
    }

    @Test func joinsNonZeroParts() {
        #expect(RestoreToast.message(T(moved: 3)) == "3枚戻しました")
        #expect(RestoreToast.message(T(moved: 3, queued: 2, pendingTotal: 2)) == "3枚戻しました・2枚は待機中")
        #expect(RestoreToast.message(T(moved: 3, notFound: 1)) == "3枚戻しました・1枚は戻せませんでした")
        #expect(RestoreToast.message(T(moved: 3, queued: 2, failedMatched: 1, pendingTotal: 2))
                == "3枚戻しました・2枚は待機中・1枚は戻せませんでした")
        #expect(RestoreToast.message(T(queued: 2, pendingTotal: 2)) == "2枚は待機中")
        #expect(RestoreToast.message(T(queued: 2, failedMatched: 1, pendingTotal: 2)) == "2枚は待機中・1枚は戻せませんでした")
    }

    @Test func matchedButAllFailed() {
        #expect(RestoreToast.message(T(failedMatched: 1)) == "1枚は戻せませんでした")
        #expect(RestoreToast.message(T(failedMatched: 1, notFound: 2)) == "3枚は戻せませんでした")
    }

    @Test func inPlaceWithOlderPending() {
        // 今回はすべて元の位置でも、以前からの待機が残っていれば待機中と出す
        #expect(RestoreToast.message(T(inPlace: 2, pendingTotal: 1)) == "1枚は待機中")
    }

    @Test func whenToShow() {
        #expect(RestoreToast.shouldShow(T(), kind: .restore))
        #expect(!RestoreToast.shouldShow(T(), kind: .undo))
        #expect(RestoreToast.shouldShow(T(inPlace: 1), kind: .undo))
        #expect(!RestoreToast.shouldShow(T(pendingTotal: 2), kind: .pendingReview))
        #expect(RestoreToast.shouldShow(T(moved: 1), kind: .pendingReview))
        #expect(RestoreToast.shouldShow(T(failedMatched: 1), kind: .pendingReview))
    }
}

@Suite struct UpdateCheckTests {
    @Test func parsesVersions() {
        #expect(AppVersion("v1.2.3")?.parts == [1, 2, 3])
        #expect(AppVersion("0.1.0")?.description == "0.1.0")
        #expect(AppVersion("1.2.x") == nil)
        #expect(AppVersion("") == nil)
    }

    @Test func comparesNumerically() {
        #expect(AppVersion("0.9.0")! < AppVersion("0.10.0")!)
        #expect(AppVersion("1.2")! == AppVersion("1.2.0")!)
        #expect(!(AppVersion("0.2.0")! < AppVersion("0.1.9")!))
    }

    @Test func parsesLatestRelease() {
        let ok = #"{"tag_name":"v0.2.0","html_url":"https://github.com/a2cnsmr/madori/releases/tag/v0.2.0","prerelease":false,"draft":false}"#
        let r = LatestRelease.parse(Data(ok.utf8))
        #expect(r?.version == AppVersion("0.2.0"))
        #expect(r?.pageURL.absoluteString == "https://github.com/a2cnsmr/madori/releases/tag/v0.2.0")

        let pre = #"{"tag_name":"v0.3.0","html_url":"https://example.com","prerelease":true}"#
        #expect(LatestRelease.parse(Data(pre.utf8)) == nil)
        #expect(LatestRelease.parse(Data("{}".utf8)) == nil)
    }
}

@Suite struct FrameWatchTests {
    private let home = Rect(x: 0, y: 50, width: 800, height: 700)
    private let t0 = Date(timeIntervalSince1970: 0)

    /// 実測した流れ方。1秒ほどで元の座標に戻る
    @Test func slidingIsNotAMove() {
        var w = FrameWatch(expected: home)
        #expect(w.observe(home.offsetBy(dx: -130, dy: 0), at: t0) == .unsettled)
        #expect(w.observe(home.offsetBy(dx: -5, dy: 0), at: t0 + 0.4) == .unsettled)
        #expect(w.observe(home, at: t0 + 1.5) == .inPlace)
    }

    @Test func realMoveIsConfirmedAfterStaying() {
        var w = FrameWatch(expected: home)
        let moved = home.offsetBy(dx: 100, dy: 40)
        #expect(w.observe(moved, at: t0) == .unsettled)
        #expect(w.observe(moved, at: t0 + 0.5) == .unsettled)
        #expect(w.observe(moved, at: t0 + 1.1) == .moved)
    }

    /// 切り替えのたびに同じタイミングで見ると、同じずれに見える
    @Test func sameOffsetOnRepeatedSwitchesIsNotAMove() {
        var w = FrameWatch(expected: home)
        let slid = home.offsetBy(dx: -130, dy: 0)
        #expect(w.observe(slid, at: t0) == .unsettled)
        w.noteSpaceChange(expectedIsProvisional: false)
        #expect(w.observe(slid, at: t0 + 2) == .unsettled)
    }

    @Test func provisionalFrameIsRelearned() {
        var w = FrameWatch(expected: home.offsetBy(dx: -130, dy: 0), provisional: true)
        #expect(w.observe(home, at: t0) == .unsettled)
        #expect(w.observe(home, at: t0 + 1.1) == .inPlace)
        #expect(w.expected == home)
        #expect(!w.provisional)
    }
}

@Suite struct GrabPointsTests {
    private let screen = Rect(x: 0, y: 0, width: 2294, height: 1490)

    @Test func staysInTitleBarAndAvoidsWindowButtons() {
        let w = Rect(x: 765, y: 50, width: 764, height: 720)
        let ps = GrabPoints.candidates(window: w, display: screen)
        #expect(!ps.isEmpty)
        #expect(ps.allSatisfy { $0.y > 50 && $0.y <= 62 && $0.x >= 765 + 84 && $0.x < 765 + 764 })
    }

    @Test func ignoresPointsOutsideTheDisplay() {
        let w = Rect(x: 2000, y: 100, width: 800, height: 600)
        let ps = GrabPoints.candidates(window: w, display: screen)
        #expect(!ps.isEmpty)
        #expect(ps.allSatisfy { $0.x <= 2274 })
        #expect(GrabPoints.candidates(window: Rect(x: 5000, y: 0, width: 500, height: 500), display: screen).isEmpty)
    }
}
