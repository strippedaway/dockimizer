import Cocoa

class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem!
    private var monitor: DockClickMonitor?
    private var trustTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        checkAccessibilityAndStart()
    }

    private var statusMenuItem: NSMenuItem!

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "dock.rectangle",
                                   accessibilityDescription: "Dockimizer")
            button.image?.isTemplate = true
        }
        let menu = NSMenu()
        statusMenuItem = NSMenuItem(title: "Waiting for permission…", action: nil, keyEquivalent: "")
        statusMenuItem.isEnabled = false
        menu.addItem(statusMenuItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit",
                                action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
        statusItem.menu = menu
    }

    private func checkAccessibilityAndStart() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if AXIsProcessTrustedWithOptions(opts) {
            startMonitor()
        } else {
            NSLog("[Dockimizer] Accessibility not granted — waiting (relaunch after granting if needed)")
            trustTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] timer in
                guard AXIsProcessTrusted() else { return }
                timer.invalidate()
                self?.trustTimer = nil
                self?.startMonitor()
            }
        }
    }

    private func startMonitor() {
        monitor = DockClickMonitor()
        monitor?.start()
        // Update menu to reflect whether the tap actually got created
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            let running = self?.monitor?.isRunning ?? false
            self?.statusMenuItem.title = running ? "Monitoring ✓" : "Tap failed — relaunch app"
            NSLog("[Dockimizer] monitor.isRunning=%d", running ? 1 : 0)
        }
    }
}
