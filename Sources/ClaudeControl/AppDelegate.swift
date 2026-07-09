import AppKit
import SwiftUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let watcher = SessionWatcher()
    private var pill: PillWindowController?
    private var cancellable: AnyCancellable?
    private let notificationManager = NotificationManager()

    // MARK: - App launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        watcher.notificationManager = notificationManager
        notificationManager.requestAuthorization()

        pill = PillWindowController(watcher: watcher)
        pill?.show()
        watcher.start()

        watcher.notificationsAuthorized = true

        // Update menu bar badge when non-idle count changes
        cancellable = watcher.$nonIdleSessions
            .receive(on: RunLoop.main)
            .sink { [weak self] sessions in
                self?.updateStatusItemImage(activeSessions: sessions)
            }
    }

    func applicationWillTerminate(_ notification: Notification) {
        watcher.stop()
    }

    // MARK: - Status item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }
        button.imageScaling = .scaleProportionallyDown
        button.image = menuBarImage(count: 0, hasLive: false)
        button.action = #selector(statusItemClicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.target = self
    }

    @MainActor
    private func menuBarImage(count: Int, hasLive: Bool) -> NSImage {
        let icon = CPMenuBarIcon(isActive: hasLive)
        let renderer = ImageRenderer(content: icon)
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2.0
        guard let img = renderer.nsImage else { return NSImage() }
        img.isTemplate = !hasLive
        return img
    }

    private func updateStatusItemImage(activeSessions: [ClaudeSession]) {
        let hasLive = activeSessions.contains(where: { $0.status == .live || $0.status == .active })
        let img = menuBarImage(count: activeSessions.count, hasLive: hasLive)
        statusItem.button?.image = img
        statusItem.button?.title = activeSessions.count > 1 ? " \(activeSessions.count)" : ""
    }

    // MARK: - Click handling

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp {
            showMenu()
        } else {
            pill?.toggle()
        }
    }

    // MARK: - Menu

    private func showMenu() {
        let menu = NSMenu()

        let title = NSMenuItem(title: sessionCountTitle, action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)

        menu.addItem(.separator())

        let posMenu = NSMenu()
        let notchItem = NSMenuItem(title: "Near Notch", action: #selector(positionNotch), keyEquivalent: "")
        let dockItem  = NSMenuItem(title: "Beside Dock", action: #selector(positionDock), keyEquivalent: "")
        notchItem.target = self
        dockItem.target  = self
        posMenu.addItem(notchItem)
        posMenu.addItem(dockItem)

        let posItem = NSMenuItem(title: "Position", action: nil, keyEquivalent: "")
        posItem.submenu = posMenu
        menu.addItem(posItem)

        let toggleItem = NSMenuItem(
            title: pill?.isVisible == true ? "Hide Pill" : "Show Pill",
            action: #selector(togglePill),
            keyEquivalent: "p"
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.statusItem.menu = nil
        }
    }

    private var sessionCountTitle: String {
        let n = watcher.nonIdleSessions.count
        switch n {
        case 0: return "Claude Code – no active sessions"
        case 1: return "Claude Code – 1 active session"
        default: return "Claude Code – \(n) active sessions"
        }
    }

    @objc private func togglePill() { pill?.toggle() }
    @objc private func positionNotch() { pill?.positionNearNotchAnimated() }
    @objc private func positionDock()  { pill?.positionBesideDock() }

    @objc private func enableNotifications() {
        notificationManager.openSystemSettings()
    }
}
