import AppKit
import MadoriCore

public enum StoreScope {
    case all
    case app(pid: pid_t)
    case window(pid: pid_t)
}

/// 保存（SPEC 5.2）。手動のみ
struct Storer {
    let store: LayoutStore
    let settings: LayoutSettings

    /// - Returns: 保存したウィンドウ数（nil = 保存できなかった）
    func run(_ scope: StoreScope, env: Environment) -> Int? {
        guard !env.displays.isEmpty else { return nil }
        let eligible = env.windows.filter { !settings.isExcluded($0.bundleID) }

        let targets: [LiveWindow]
        switch scope {
        case .all:
            targets = eligible
        case .app(let pid):
            targets = eligible.filter { $0.pid == pid }
        case .window(let pid):
            guard let el = AX.focusedWindow(pid: pid), let wid = AX.windowNumber(el),
                  let w = eligible.first(where: { $0.windowNumber == wid }) else { return nil }
            targets = [w]
        }

        let order = Matcher.assignOrder(env.windows.map { ($0.bundleID, $0.windowNumber) })
        let newWindows: [StoredWindow] = targets.compactMap { w in
            guard let di = env.displayIndex(uuid: w.displayUUID) else { return nil }
            let d = env.displays[di]
            return StoredWindow(
                bundleID: w.bundleID, appName: w.appName, title: w.title,
                orderInApp: order[w.windowNumber] ?? 0, display: di,
                space: storedSpace(for: w, display: d, env: env),
                frame: Coordinates.local(w.frame, in: d.bounds),
                windowNumber: w.windowNumber)
        }

        // 1枚もなければ、保存済みの間取りを空で上書きしない
        guard !newWindows.isEmpty else {
            Log.info("保存: 対象のウィンドウが 0 枚のため、間取りは変えない（\(scopeLabel(scope))）")
            logDropped(env)
            return nil
        }

        let displays = env.displays.enumerated().map { i, d in
            StoredDisplay(index: i, kind: d.kind, size: Size(width: d.bounds.width, height: d.bounds.height),
                          spaceCount: env.spaces?[d.uuid]?.normalSpaces.count ?? 0, reference: d.reference)
        }

        var layout = store.layout(forKey: env.key) ?? Layout(configurationKey: env.key, displays: displays, windows: [])
        layout.displays = displays
        layout.storedAt = Date()
        switch scope {
        case .all:
            layout.windows = newWindows
        case .app:
            let bundles = Set(targets.map(\.bundleID))
            layout.windows.removeAll { bundles.contains($0.bundleID) }
            layout.windows += newWindows
        case .window:
            // この1枚に対応していた保存情報を差し替える
            let m = Matcher.match(stored: layout.windows, live: env.candidates(targets))
            let replaced = Set(m.map(\.storedID))
            layout.windows.removeAll { replaced.contains($0.id) }
            layout.windows += newWindows
        }
        store.upsert(layout)
        Log.info("保存: \(layout.displayName) に \(newWindows.count) 枚（\(scopeLabel(scope))）")
        for w in newWindows {
            Log.info("  - \(w.bundleID) 「\(Log.includesTitles ? w.title ?? "" : "…")」 display=\(w.display) space=\(w.space.map { "\($0.index)/\($0.uuid.prefix(8))" } ?? "-") frame=\(w.frame)")
        }
        logDropped(env)
        return newWindows.count
    }

    private func logDropped(_ env: Environment) {
        guard !env.dropped.isEmpty else { return }
        Log.info("保存の対象から外したウィンドウ: \(env.dropped.count) 枚")
        for d in env.dropped { Log.info("  x \(d)") }
    }

    private func storedSpace(for w: LiveWindow, display: DisplaySnapshot, env: Environment) -> StoredSpace? {
        guard env.spaces != nil, !env.isAssignedToAllSpaces(w.bundleID),
              let sid = w.singleSpaceID, let ds = env.spaces?[display.uuid],
              let idx = ds.normalIndex(of: sid), let uuid = env.spaceUUID(of: sid) else { return nil }
        return StoredSpace(index: idx, uuid: uuid)
    }

    private func scopeLabel(_ s: StoreScope) -> String {
        switch s {
        case .all: "すべて"
        case .app: "アプリ"
        case .window: "ウィンドウ"
        }
    }
}
