import AppKit
import MadoriEngine

/// 復元・保存の結果のトースト（SPEC 5.12、9.5）。
/// メニューバーの Madori のアイコンの真下に小さく出し、数秒で消す。macOS の通知は使わない
@MainActor
final class ToastController {
    private static let duration: TimeInterval = 3
    private static let durationWithPending: TimeInterval = 5
    /// カーソルが離れてから消えるまで
    private static let afterHover: TimeInterval = 1.5
    private static let gap: CGFloat = 6

    /// アイコンの位置を返す（画面座標）。取れなければ nil
    private let anchor: () -> NSRect?
    /// トーストをクリックしたとき（メニューを開く）
    private let onClick: () -> Void

    private var panel: ToastPanel?
    private var label: NSTextField?
    private var hideTimer: Timer?
    private var duration: TimeInterval = ToastController.duration
    private var hovering = false
    /// 表示のたびに増やす。古い表示の動きの後始末が、新しい表示の位置を上書きしないように
    private var generation = 0

    init(anchor: @escaping () -> NSRect?, onClick: @escaping () -> Void) {
        self.anchor = anchor
        self.onClick = onClick
    }

    func show(_ text: String, hasPending: Bool) {
        let panel = self.panel ?? makePanel()
        guard let label else { return }
        let wasVisible = panel.isVisible && panel.alphaValue > 0
        generation += 1
        let gen = generation
        label.stringValue = text
        label.setAccessibilityLabel(text)

        let size = label.intrinsicContentSize
        let frameSize = NSSize(width: ceil(size.width) + 28, height: ceil(size.height) + 16)
        let origin = position(for: frameSize)
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if wasVisible {
            // 表示中なら重ねずに置き換える
            panel.setFrame(NSRect(origin: origin, size: frameSize), display: true)
        } else {
            let start = reduceMotion ? origin : NSPoint(x: origin.x, y: origin.y + 6)
            panel.setFrame(NSRect(origin: start, size: frameSize), display: false)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            let final = NSRect(origin: origin, size: frameSize)
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.18
                panel.animator().alphaValue = 1
                // setFrameOrigin は animator を通しても動かない（開始位置のまま残った）ので、setFrame を使う
                if !reduceMotion { panel.animator().setFrame(final, display: true) }
            }, completionHandler: {
                MainActor.assumeIsolated { [weak self] in
                    // 動きが途中で止まっても、最後は必ず決めた位置に置く
                    guard self?.generation == gen, panel.frame != final else { return }
                    panel.setFrame(final, display: true)
                }
            })
        }

        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: text,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])

        duration = hasPending ? Self.durationWithPending : Self.duration
        Log.info("トースト: \(text)")
        if !hovering { scheduleHide(after: duration) }
    }

    func hide() {
        hideTimer?.invalidate()
        hideTimer = nil
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                // フェード中に次のトーストが出ていれば消さない
                guard let self, let p = self.panel, self.hideTimer == nil, !self.hovering, p.alphaValue == 0 else { return }
                p.orderOut(nil)
            }
        })
    }

    // MARK: 位置

    /// アイコンの真下。アイコンの位置が取れないときは、メインの画面の上端中央
    private func position(for size: NSSize) -> NSPoint {
        if let a = anchor(), let screen = NSScreen.screens.first(where: { $0.frame.intersects(a) }), Self.isUsable(a, on: screen) {
            let x = min(max(a.midX - size.width / 2, screen.visibleFrame.minX + 4), screen.visibleFrame.maxX - size.width - 4)
            // 縦はメニューバーの下端を基準にする（アイコンの下端はメニューバーの中にある）
            return NSPoint(x: x, y: min(a.minY, screen.visibleFrame.maxY) - Self.gap - size.height)
        }
        let screen = NSScreen.main ?? NSScreen.screens.first
        Log.info("トーストの位置: アイコンの位置が使えないため、画面上端の中央に出す（アイコン: \(anchor().map { "\($0)" } ?? "取れない")）")
        let f = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: f.midX - size.width / 2, y: f.maxY - Self.gap - size.height)
    }

    /// アイコンが画面上に見えているか。メニューバーが隠れている・ノッチの裏にある等は使わない
    private static func isUsable(_ a: NSRect, on screen: NSScreen) -> Bool {
        let center = NSPoint(x: a.midX, y: a.midY)
        guard a.width > 0, a.height > 0, screen.frame.contains(center) else { return false }
        // メニューバーが出ていれば、アイコンの中心はメニューバーの中（表示領域 visibleFrame より上）にある。
        // メニューバーを自動で隠しているときは visibleFrame が画面の上端まで広がるので、ここで外れる
        guard center.y >= screen.visibleFrame.maxY else { return false }
        // ノッチの裏（左右の補助領域のどちらにも入っていない）
        if screen.safeAreaInsets.top > 0 {
            let areas = [screen.auxiliaryTopLeftArea, screen.auxiliaryTopRightArea].compactMap { $0 }
            if !areas.isEmpty, !areas.contains(where: { $0.minX <= a.midX && a.midX <= $0.maxX }) { return false }
        }
        return true
    }

    // MARK: 表示時間

    private func scheduleHide(after t: TimeInterval) {
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: t, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.hideTimer = nil
                self?.hide()
            }
        }
    }

    private func hoverChanged(_ inside: Bool) {
        hovering = inside
        if inside {
            // カーソルが乗っている間は消さない
            hideTimer?.invalidate()
            hideTimer = nil
            if let panel, panel.isVisible { panel.alphaValue = 1 }
        } else {
            scheduleHide(after: Self.afterHover)
        }
    }

    // MARK: パネル

    private func makePanel() -> ToastPanel {
        let p = ToastPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 32),
                           styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isFloatingPanel = true
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.hidesOnDeactivate = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isReleasedWhenClosed = false
        p.animationBehavior = .none

        let content = ToastView(frame: p.contentLayoutRect)
        content.material = .popover
        content.blendingMode = .behindWindow
        content.state = .active
        content.wantsLayer = true
        content.layer?.cornerRadius = 10
        content.layer?.masksToBounds = true
        content.autoresizingMask = [.width, .height]
        content.onClick = { [weak self] in
            self?.hide()
            self?.onClick()
        }
        content.onHover = { [weak self] inside in self?.hoverChanged(inside) }
        content.setAccessibilityRole(.button)
        content.setAccessibilityHelp("クリックすると Madori のメニューを開きます")

        let l = NSTextField(labelWithString: "")
        l.font = .systemFont(ofSize: 13, weight: .medium)
        l.textColor = .labelColor
        l.alignment = .center
        l.lineBreakMode = .byClipping
        l.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(l)
        NSLayoutConstraint.activate([
            l.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            l.centerYAnchor.constraint(equalTo: content.centerYAnchor),
        ])

        p.contentView = content
        panel = p
        label = l
        return p
    }
}

/// キーウィンドウにならないパネル（前面のアプリ・入力先を変えない）
private final class ToastPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class ToastView: NSVisualEffectView {
    var onClick: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    private var tracking: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(t)
        tracking = t
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }

    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return true
    }
}
