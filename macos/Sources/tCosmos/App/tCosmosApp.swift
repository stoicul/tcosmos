import AppKit
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    public var statusItem: NSStatusItem?
    public var popover: NSPopover?
    public var mainWindow: NSWindow?
    public let appState = AppState()

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        setupMainMenu()
        appState.bootstrap()

        if appState.settings.showMenuBarItem {
            setupStatusBarItem()
        }
        showMainWindow()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        appState.shutdownAllSessions()
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    public func showMainWindow() {
        if mainWindow == nil {
            let rootView = DashboardView(appState: appState)
            let hostingController = NSHostingController(rootView: rootView)

            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1240, height: 780),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.title = "tCosmos — macOS Terminal Manager"
            window.minSize = NSSize(width: 880, height: 540)
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.backgroundColor = .clear
            window.titlebarAppearsTransparent = true
            window.contentViewController = hostingController
            window.center()
            window.setFrameAutosaveName("tCosmosMainWindowAutosave")
            self.mainWindow = window
        }

        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = createMenuBarLogoImage()
            button.title = ""
            button.toolTip = "tCosmos: macOS Terminal Manager"
            button.action = #selector(togglePopover)
            button.target = self
        }
        self.statusItem = item

        let popover = NSPopover()
        popover.contentSize = NSSize(width: 320, height: 310)
        popover.behavior = .transient
        let popupView = MenuBarPopoverView(appState: appState) { [weak self] in
            self?.popover?.performClose(nil)
            self?.showMainWindow()
        }
        popover.contentViewController = NSHostingController(rootView: popupView)
        self.popover = popover
    }

    @objc private func togglePopover() {
        guard let button = statusItem?.button, let popover = popover else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App Menu
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About tCosmos", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Settings...", action: #selector(menuOpenSettings), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit tCosmos", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        // Shell Menu
        let shellMenuItem = NSMenuItem()
        mainMenu.addItem(shellMenuItem)
        let shellMenu = NSMenu(title: "Shell")
        shellMenu.addItem(withTitle: "New Tab", action: #selector(menuNewTab), keyEquivalent: "t")
        shellMenu.addItem(withTitle: "Split Right", action: #selector(menuSplitRight), keyEquivalent: "d")
        let splitDownItem = NSMenuItem(title: "Split Down", action: #selector(menuSplitDown), keyEquivalent: "D")
        splitDownItem.keyEquivalentModifierMask = [.command, .shift]
        shellMenu.addItem(splitDownItem)
        shellMenu.addItem(.separator())
        shellMenu.addItem(withTitle: "Close Pane", action: #selector(menuClosePane), keyEquivalent: "w")
        shellMenuItem.submenu = shellMenu

        // View Menu
        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(withTitle: "Toggle Sidebar", action: #selector(menuToggleSidebar), keyEquivalent: "b")
        let paletteItem = NSMenuItem(title: "Command Palette", action: #selector(menuCommandPalette), keyEquivalent: "P")
        paletteItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(paletteItem)
        viewMenu.addItem(withTitle: "Find in Terminal", action: #selector(menuToggleFind), keyEquivalent: "f")
        viewMenuItem.submenu = viewMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func menuNewTab() { appState.openNewTab() }
    @objc private func menuSplitRight() { appState.splitFocusedPane(direction: .horizontal) }
    @objc private func menuSplitDown() { appState.splitFocusedPane(direction: .vertical) }
    @objc private func menuClosePane() {
        if let paneId = appState.focusedPaneId {
            appState.closePane(paneId)
        }
    }
    @objc private func menuToggleSidebar() { appState.toggleSidebar() }
    @objc private func menuCommandPalette() { appState.activeSheet = .commandPalette }
    @objc private func menuToggleFind() { appState.showSearchBar.toggle() }
    @objc private func menuOpenSettings() { appState.activeSheet = .settings }

    private func createMenuBarLogoImage() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let w = rect.width
            let h = rect.height

            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setFillColor(NSColor.black.cgColor)

            ctx.saveGState()
            ctx.translateBy(x: center.x, y: center.y)
            ctx.rotate(by: -32 * .pi / 180)
            ctx.setLineWidth(1.0)
            ctx.strokeEllipse(in: CGRect(x: -w * 0.47, y: -h * 0.21, width: w * 0.94, height: h * 0.42))
            ctx.restoreGState()

            ctx.setLineWidth(1.35)
            ctx.strokeEllipse(in: CGRect(x: center.x - w * 0.30, y: center.y - h * 0.30, width: w * 0.60, height: h * 0.60))

            let dotR: CGFloat = 1.0
            let spacing: CGFloat = 2.3
            ctx.fillEllipse(in: CGRect(x: center.x - spacing - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2))
            ctx.fillEllipse(in: CGRect(x: center.x - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2))
            ctx.fillEllipse(in: CGRect(x: center.x + spacing - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2))
            return true
        }
        image.isTemplate = true
        return image
    }
}
