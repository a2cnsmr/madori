import AppKit
import MadoriCore

/// アクティブな画面のウィンドウをタイル状に並べる（SPEC 5.15）
@MainActor
struct Tiler {
    let catalog: WindowCatalog
    let restorer: Restorer
    let settings: LayoutSettings

    /// 並べて、結果の文言を返す
    func run() -> String {
        let env = Environment.capture(catalog: catalog)
        guard let display = activeDisplay(env), let area = DisplayService.visibleArea(uuid: display.uuid) else {
            Log.warn("タイル: 対象の画面が分からない")
            return TileLayout.message(placed: 0, overflowed: 0)
        }
        // 手前にあるものから。隠したアプリのウィンドウは画面上にないので、ここで外れる
        let targets = WindowCatalog.frontToBack().compactMap { env.window($0) }.filter {
            $0.isOnVisibleSpace && $0.displayUUID == display.uuid && !settings.isExcluded($0.bundleID)
        }
        let cells = TileLayout.frames(count: targets.count, in: area)
        Log.info("タイル: \(display.name) の \(targets.count) 枚を \(area) に並べる")

        // 1枚も動かないなら、取り消し用の記録は上書きしない（続けて2回実行しても、元の配置に戻せる）
        let ids = Set(targets.map(\.windowNumber))
        if zip(targets, cells).contains(where: { !$0.frame.isClose(to: $1) }) {
            restorer.takeUndoSnapshot(env: env, only: ids)
        }
        // 並べたものを、待機リストがあとから動かさないようにする
        restorer.cancelPending(windows: ids)

        var got = zip(targets, cells).map { place($0, $1) }
        // 収まらなかったものだけ、まとめて1回だけ再試行する（SPEC 9.2）
        let retry = targets.indices.filter { !fits(got[$0], cells[$0]) }
        if !retry.isEmpty {
            usleep(150_000)
            for i in retry { got[i] = place(targets[i], cells[i]) }
        }

        var placed = 0
        for (i, w) in targets.enumerated() {
            if fits(got[i], cells[i]) { placed += 1; continue }
            Log.info("  - \(w.label.forLog): 枠に収まらない（枠 \(cells[i])、実際 \(got[i].map { "\($0)" } ?? "取れない")）")
            // 最小サイズなどで枠より大きいままのものは、画面の外へはみ出さないように寄せる
            if let g = got[i], let ax = w.ax {
                let s = TileLayout.shifted(g, into: area)
                if !s.isClose(to: g) { AX.setFrame(ax, pid: w.pid, to: s.cgRect) }
            }
        }
        return TileLayout.message(placed: placed, overflowed: targets.count - placed)
    }

    private func place(_ w: LiveWindow, _ cell: Rect) -> Rect? {
        w.ax.flatMap { AX.setFrame($0, pid: w.pid, to: cell.cgRect) }.map(Rect.init)
    }

    private func fits(_ got: Rect?, _ cell: Rect) -> Bool {
        got.map { TileLayout.fits($0, in: cell) } ?? false
    }

    /// フォーカスのあるウィンドウが載っている画面。なければ、macOS がキー入力の対象とする画面
    private func activeDisplay(_ env: Environment) -> DisplaySnapshot? {
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != getpid(),
           let ax = AX.focusedWindow(pid: front.processIdentifier) {
            if let wid = AX.windowNumber(ax), let w = env.window(wid), let d = env.display(uuid: w.displayUUID) { return d }
            // 並べる対象でないウィンドウ（ダイアログ等）にフォーカスがあるときは、位置から決める
            if let f = AX.frame(ax), let i = Coordinates.bestDisplay(for: Rect(f), among: env.displays.map(\.bounds)) {
                return env.displays[i]
            }
        }
        return NSScreen.main.flatMap(DisplayService.uuid(of:)).flatMap { env.display(uuid: $0) }
    }
}
