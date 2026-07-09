import AppKit

// @main gives us a @MainActor-annotated static func main()
// so we can safely create our @MainActor AppDelegate here.
@main
struct ClaudeControlEntry {
    @MainActor
    static func main() {
        // Kill any existing instance before launching so there's never two running.
        let bundleID = "dev.rranjan.claudecontrol"
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            where app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            app.terminate()
        }

        NSApplication.shared.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        NSApplication.shared.delegate = delegate
        NSApplication.shared.run()
    }
}
