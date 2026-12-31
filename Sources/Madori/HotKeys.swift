import AppKit
import Carbon.HIToolbox
import MadoriEngine

/// グローバルショートカット（SPEC 5.8）。Carbon の RegisterEventHotKey を使う
final class HotKeys {
    enum Action: UInt32 { case store = 1, restore = 2, tile = 3 }

    private var refs: [Action: EventHotKeyRef] = [:]
    private var handlers: [Action: () -> Void] = [:]
    private var installed = false
    fileprivate static var shared: HotKeys?

    init() { HotKeys.shared = self }

    func set(_ action: Action, _ spec: HotKeySpec?, handler: @escaping () -> Void) {
        installIfNeeded()
        if let r = refs[action] { UnregisterEventHotKey(r); refs[action] = nil }
        handlers[action] = handler
        guard let spec else { return }
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x4D44_4F52), id: action.rawValue) // 'MDOR'
        let status = RegisterEventHotKey(spec.keyCode, spec.modifiers, id, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref { refs[action] = ref } else { Log.warn("ショートカットを登録できません（\(spec.display)、\(status)）") }
    }

    private func installIfNeeded() {
        guard !installed else { return }
        installed = true
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            if let a = HotKeys.Action(rawValue: id.id) {
                DispatchQueue.main.async { HotKeys.shared?.handlers[a]?() }
            }
            return noErr
        }, 1, &type, nil, nil)
    }

    /// NSEvent からショートカットの指定を作る（修飾キーが1つ以上必要）
    static func spec(from e: NSEvent) -> HotKeySpec? {
        let f = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var m: UInt32 = 0
        var s = ""
        if f.contains(.control) { m |= UInt32(controlKey); s += "⌃" }
        if f.contains(.option) { m |= UInt32(optionKey); s += "⌥" }
        if f.contains(.shift) { m |= UInt32(shiftKey); s += "⇧" }
        if f.contains(.command) { m |= UInt32(cmdKey); s += "⌘" }
        guard m != 0, m != UInt32(shiftKey) else { return nil }
        let ch = (e.charactersIgnoringModifiers ?? "").uppercased()
        return HotKeySpec(keyCode: UInt32(e.keyCode), modifiers: m, display: s + (ch.isEmpty ? "#\(e.keyCode)" : ch))
    }
}
