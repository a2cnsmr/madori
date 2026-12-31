import AppKit
import SwiftUI
import MadoriCore
import MadoriEngine

/// 設定と間取りの編集の窓を開く
@MainActor
final class WindowPresenter {
    private var settingsWindow: NSWindow?
    private var layoutsWindow: NSWindow?
    private unowned let app: AppController

    init(app: AppController) { self.app = app }

    func showSettings() {
        settingsWindow = present(settingsWindow, title: "Madori の設定",
                                 view: SettingsView(settings: app.settings, app: app), size: NSSize(width: 560, height: 620))
    }

    func showLayouts() {
        layoutsWindow = present(layoutsWindow, title: "保存済みの間取り",
                                view: LayoutsView(store: app.engine.store, currentKey: { [engine = app.engine] in engine.configurationKey }), size: NSSize(width: 760, height: 560))
    }

    private func present<V: View>(_ existing: NSWindow?, title: String, view: V, size: NSSize) -> NSWindow {
        let w = existing ?? {
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = title
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: view)
            w.setContentSize(size)
            w.center()
            return w
        }()
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
        return w
    }
}

// MARK: - 設定（SPEC 5.10）

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    let app: AppController
    @State private var recording: HotKeys.Action?
    @State private var monitor: Any?
    @State private var newExclusion = ""

    var body: some View {
        Form {
            Section("一般") {
                Toggle("ログイン時に起動", isOn: Binding(get: { settings.launchAtLogin }, set: { settings.launchAtLogin = $0 }))
            }
            Section("自動復元") {
                Toggle("モニターの接続・切断、解像度・配置の変更", isOn: $settings.autoOnDisplayChange)
                Toggle("スリープからの復帰", isOn: $settings.autoOnWake)
                Toggle("アプリの起動（現れたウィンドウを戻す）", isOn: $settings.autoOnAppLaunch)
                Toggle("Space を自動で切り替えて戻す", isOn: $settings.autoSwitchSpaces)
                Text("オンにすると、表示されていない Space のウィンドウも、Space を一瞬切り替えて戻します。画面が切り替わり、マウスカーソルも一時的に動きます。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("ショートカット") {
                hotKeyRow("すべてのウィンドウを保存", .store, settings.storeHotKey)
                hotKeyRow("ウィンドウを復元", .restore, settings.restoreHotKey)
                hotKeyRow("ウィンドウをタイル状に並べる", .tile, settings.tileHotKey)
            }
            Section("除外するアプリ（保存も復元もタイル配置もしない）") {
                ForEach(settings.excludedBundleIDs, id: \.self) { id in
                    HStack {
                        Text(appName(id)).frame(maxWidth: .infinity, alignment: .leading)
                        Text(id).foregroundStyle(.secondary).font(.caption)
                        Button("削除") { settings.excludedBundleIDs.removeAll { $0 == id } }
                    }
                }
                HStack {
                    Menu("起動中のアプリから追加") {
                        ForEach(runningApps(), id: \.self) { id in
                            Button(appName(id)) { add(id) }
                        }
                    }
                    TextField("bundle ID", text: $newExclusion).onSubmit { add(newExclusion) }
                    Button("追加") { add(newExclusion) }
                }
            }
            Section("権限") {
                LabeledContent("アクセシビリティ") {
                    Text(app.engine.permission == .granted ? "許可済み（実際に読めることを確認）" : (app.engine.permission.message ?? ""))
                        .foregroundStyle(app.engine.permission == .granted ? Color.secondary : Color.red)
                }
                LabeledContent("Spaces") {
                    Text(SpaceService.status.message ?? "対応中").foregroundStyle(.secondary)
                }
                HStack {
                    Button("システム設定を開く") { Permissions.openSettings() }
                    Button("許可の記録をリセットして付け直す") { app.resetPermission() }
                }
            }
        }
        .formStyle(.grouped)
        .onDisappear { stopRecording() }
    }

    private func hotKeyRow(_ title: String, _ action: HotKeys.Action, _ spec: HotKeySpec?) -> some View {
        HStack {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
            Button(recording == action ? "キーを押してください…" : (spec?.display ?? "未設定")) { startRecording(action) }
            if spec != nil {
                Button("消去") { setHotKey(action, nil) }
            }
        }
    }

    private func startRecording(_ action: HotKeys.Action) {
        stopRecording()
        recording = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == 53 { stopRecording(); return nil } // Esc でやめる
            if let s = HotKeys.spec(from: e) { setHotKey(action, s); stopRecording(); return nil }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
    }

    private func setHotKey(_ a: HotKeys.Action, _ s: HotKeySpec?) {
        switch a {
        case .store: settings.storeHotKey = s
        case .restore: settings.restoreHotKey = s
        case .tile: settings.tileHotKey = s
        }
        app.applyHotKeys()
    }

    private func add(_ id: String) {
        let t = id.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !settings.excludedBundleIDs.contains(t) else { return }
        settings.excludedBundleIDs.append(t)
        newExclusion = ""
    }

    private func runningApps() -> [String] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
            .compactMap(\.bundleIdentifier).filter { !settings.excludedBundleIDs.contains($0) && $0 != Bundle.main.bundleIdentifier }
            .sorted { appName($0) < appName($1) }
    }

    private func appName(_ id: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return id
    }
}

// MARK: - 保存済みの間取り（SPEC 5.9）

struct LayoutsView: View {
    @ObservedObject var store: LayoutStore
    let currentKey: () -> String
    @State private var selection: UUID?

    var body: some View {
        NavigationSplitView {
            List(store.layouts, selection: $selection) { l in
                VStack(alignment: .leading) {
                    Text(l.displayName)
                    Text(ConfigurationKey.describe(l.configurationKey)).font(.caption).foregroundStyle(.secondary)
                }.tag(l.id)
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        } detail: {
            if let id = selection, let l = store.layouts.first(where: { $0.id == id }) {
                LayoutDetail(store: store, layout: l)
            } else {
                Text(store.layouts.isEmpty ? "保存済みの間取りはまだありません" : "間取りを選んでください")
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear {
            let key = currentKey()
            selection = store.layout(forKey: key)?.id ?? store.layouts.first?.id
        }
    }
}

private struct LayoutDetail: View {
    @ObservedObject var store: LayoutStore
    let layout: MadoriCore.Layout
    @State private var name = ""
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("名前（例: 自宅、オフィス）", text: $name).onSubmit { store.rename(layoutID: layout.id, to: name) }
                Button("名前を保存") { store.rename(layoutID: layout.id, to: name) }
                Spacer()
                Button("この間取りを削除", role: .destructive) { confirmDelete = true }
            }
            Text("\(ConfigurationKey.describe(layout.configurationKey)) ・ 保存: \(layout.storedAt.formatted(date: .abbreviated, time: .shortened)) ・ \(layout.windows.count) 枚")
                .font(.caption).foregroundStyle(.secondary)
            List {
                ForEach(layout.displays, id: \.index) { d in
                    Section("\(d.kind == .builtin ? "内蔵" : "外部") \(Int(d.size.width))x\(Int(d.size.height))（\(d.reference.name)）") {
                        let ws = layout.windows.filter { $0.display == d.index }
                        let groups = Dictionary(grouping: ws) { $0.space?.index ?? 0 }
                        ForEach(groups.keys.sorted(), id: \.self) { s in
                            Text(s == 0 ? "Space を記録していないウィンドウ" : "Space \(s)")
                                .font(.caption.bold()).foregroundStyle(.secondary)
                            ForEach(groups[s]!) { w in
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(w.appName + (w.title.map { "「\($0)」" } ?? ""))
                                        Text("x \(Int(w.frame.x))  y \(Int(w.frame.y))  \(Int(w.frame.width))×\(Int(w.frame.height))")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("削除") { store.delete(windowID: w.id, in: layout.id) }
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding()
        .onAppear { name = layout.name ?? "" }
        .onChange(of: layout.id) { name = layout.name ?? "" }
        .confirmationDialog("「\(layout.displayName)」を削除しますか？", isPresented: $confirmDelete) {
            Button("削除", role: .destructive) { store.delete(layoutID: layout.id) }
        }
    }
}
