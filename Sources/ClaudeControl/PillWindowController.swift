import AppKit
import SwiftUI

// MARK: - Custom panel that reliably receives clicks even when another app is active

private final class PillPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - Pill window controller

@MainActor
final class PillWindowController {
    private var window: PillPanel!
    private var hostingController: NSHostingController<AnyView>!
    private let watcher: SessionWatcher

    var isVisible: Bool { window?.isVisible == true }

    // MARK: - Init

    init(watcher: SessionWatcher) {
        self.watcher = watcher
        buildWindow()
    }

    // MARK: - Window construction

    private func buildWindow() {
        window = PillPanel(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 50),
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        window.isOpaque       = false
        window.backgroundColor = .clear
        window.hasShadow      = true
        window.isMovableByWindowBackground = true
        window.acceptsMouseMovedEvents = true

        let rootView = PillView(
            watcher: watcher,
            onSizeChange: { [weak self] size in
                self?.resize(to: size)
            }
        )

        hostingController = NSHostingController(rootView: AnyView(rootView))
        hostingController.view.layer?.isOpaque = false
        hostingController.view.wantsLayer = true
        window.contentViewController = hostingController

        positionNearNotch()
    }

    // MARK: - Positioning

    private func positionNearNotch() {
        guard let screen = NSScreen.main else { return }
        let sf   = screen.frame
        let sai  = screen.safeAreaInsets
        let menuBarH: CGFloat = 24

        let pillW: CGFloat = 360
        let pillH: CGFloat = 50

        let x = sf.midX - pillW / 2
        let y = sf.maxY - menuBarH - sai.top - pillH - 6

        window.setFrame(NSRect(x: x, y: y, width: pillW, height: pillH), display: false)
    }

    func positionBesideDock() {
        guard let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        let pillW: CGFloat = 360
        let pillH: CGFloat = window.frame.height

        let x = visible.minX > 0
            ? visible.minX + 8
            : visible.maxX - pillW - 8

        let y = visible.midY - pillH / 2
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            window.animator().setFrame(NSRect(x: x, y: y, width: pillW, height: pillH), display: true)
        }
    }

    func positionNearNotchAnimated() {
        positionNearNotch()
        window.orderFront(nil)
    }

    // MARK: - Resize

    private func resize(to size: CGSize) {
        guard size.height > 10 else { return }
        var frame = window.frame
        let oldH = frame.height
        let newH = ceil(size.height)
        guard abs(newH - oldH) > 1 else { return }
        frame.origin.y += oldH - newH
        frame.size.height = newH
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.20
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().setFrame(frame, display: true)
        }
    }

    // MARK: - Visibility

    func show() { window.orderFrontRegardless() }
    func hide() { window.orderOut(nil) }
    func toggle() { isVisible ? hide() : show() }
}
