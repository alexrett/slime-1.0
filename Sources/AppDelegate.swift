import AppKit

class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var slimeView: SlimeView!
    var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let screen = NSScreen.main else { return }
        let screenRect = screen.frame

        // Fullscreen borderless transparent window
        window = NSWindow(
            contentRect: screenRect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.level = .floating
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false

        slimeView = SlimeView(frame: screenRect)
        window.contentView = slimeView

        window.makeKeyAndOrderFront(nil)

        // Pass our window ID to the tracker so it can exclude itself
        let windowID = CGWindowID(window.windowNumber)
        slimeView.setOwnWindowID(windowID)

        setupMenuBarIcon()
    }

    private func setupMenuBarIcon() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        if let button = statusItem.button {
            button.title = "~"
            button.toolTip = "Slime Pet"
        }

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Slime Pet", action: nil, keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)

        statusItem.menu = menu
    }
}
