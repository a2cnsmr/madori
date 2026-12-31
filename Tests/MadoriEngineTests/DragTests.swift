import Testing
@testable import MadoriEngine

/// マウスを占有してよいのは、「今すぐ戻す」を選んだ時だけ（SPEC 5.5）
@Suite @MainActor
struct DragTests {
    private func wait(_ desk: FakeDesk) async throws {
        try await Task.sleep(for: .milliseconds(50))
        while desk.engine.restorer.busy { try await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func restoringNeverTakesTheMouse() async throws {
        let desk = FakeDesk(windows: 1, visible: true)
        desk.engine.restore(env: desk.env)
        try await wait(desk)
        #expect(desk.drags == 0)
        #expect(desk.engine.restorer.pending.count == 1)
    }

    @Test func forcingMayTakeTheMouse() async throws {
        let desk = FakeDesk(windows: 1, visible: true)
        desk.fillPending()
        desk.engine.forcePending()
        try await wait(desk)
        #expect(desk.drags == 1)
    }
}
