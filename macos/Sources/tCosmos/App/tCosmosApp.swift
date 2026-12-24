import AppKit
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    public var statusItem: NSStatusItem?
    public var popover: NSPopover?
    public var mainWindow: NSWindow?
    public let appState = AppState()
    private var lifecycleObservers: [NSObjectProtocol] = []

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        setupMainMenu()
        appState.bootstrap()

        appState.onSettingsChanged = { [weak self] newSettings in
            self?.syncMenuBarItem(enabled: newSettings.showMenuBarItem)
            self?.applyWindowOpacity(for: newSettings)
        }
        syncMenuBarItem(enabled: appState.settings.showMenuBarItem)
        installAppLifecycleObservers()
        showMainWindow()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        for obs in lifecycleObservers {
            NotificationCenter.default.removeObserver(obs)
        }
        lifecycleObservers.removeAll()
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
                contentRect: NSRect(x: 0, y: 0, width: 1320, height: 840),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.title = "Terminal Cosmos"
            window.minSize = NSSize(width: 900, height: 560)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentViewController = hostingController
            window.center()
            window.setFrameAutosaveName("tCosmosMainWindowAutosave")
            self.mainWindow = window
            applyWindowOpacity(for: appState.settings)
            installWindowLifecycleObservers(for: window)
        }

        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func applyWindowOpacity(for settings: AppSettings) {
        guard let window = mainWindow else { return }
        let translucent = settings.isTerminalTranslucent
        window.isOpaque = !translucent
        window.backgroundColor = translucent ? .clear : NSColor(CosmosUI.bgRoot)
    }

    private func installAppLifecycleObservers() {
        let nc = NotificationCenter.default
        lifecycleObservers.append(
            nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let visible = self.mainWindow?.occlusionState.contains(.visible) ?? true
                    self.appState.updateAppLifecycle(isActive: true, isVisible: visible)
                }
            }
        )
        lifecycleObservers.append(
            nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.appState.updateAppLifecycle(isActive: false)
                }
            }
        )
    }

    private func installWindowLifecycleObservers(for window: NSWindow) {
        let nc = NotificationCenter.default
        let updateVisibility: @Sendable (Notification) -> Void = { [weak self, weak window] _ in
            Task { @MainActor [weak self, weak window] in
                guard let self, let window else { return }
                let visible = !window.isMiniaturized && window.occlusionState.contains(.visible)
                self.appState.updateAppLifecycle(isVisible: visible)
            }
        }
        lifecycleObservers.append(
            nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main, using: updateVisibility)
        )
        lifecycleObservers.append(
            nc.addObserver(forName: NSWindow.didMiniaturizeNotification, object: window, queue: .main, using: updateVisibility)
        )
        lifecycleObservers.append(
            nc.addObserver(forName: NSWindow.didDeminiaturizeNotification, object: window, queue: .main, using: updateVisibility)
        )
    }

    private func syncMenuBarItem(enabled: Bool) {
        if enabled && statusItem == nil {
            setupStatusBarItem()
        } else if !enabled, let existing = statusItem {
            popover?.performClose(nil)
            NSStatusBar.system.removeStatusItem(existing)
            statusItem = nil
            popover = nil
        }
    }

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = createMenuBarLogoImage()
            button.title = ""
            button.toolTip = "Terminal Cosmos"
            button.action = #selector(togglePopover)
            button.target = self
        }
        self.statusItem = item

        let popover = NSPopover()
        popover.contentSize = NSSize(width: 330, height: 320)
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)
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
        let dupItem = NSMenuItem(title: "Duplicate Active Tab", action: #selector(menuDuplicateTab), keyEquivalent: "T")
        dupItem.keyEquivalentModifierMask = [.command, .shift]
        shellMenu.addItem(dupItem)
        shellMenu.addItem(.separator())
        shellMenu.addItem(withTitle: "Split Right", action: #selector(menuSplitRight), keyEquivalent: "d")
        let splitDownItem = NSMenuItem(title: "Split Down", action: #selector(menuSplitDown), keyEquivalent: "D")
        splitDownItem.keyEquivalentModifierMask = [.command, .shift]
        shellMenu.addItem(splitDownItem)
        shellMenu.addItem(.separator())
        shellMenu.addItem(withTitle: "Next Split Pane", action: #selector(menuNextPane), keyEquivalent: "]")
        shellMenu.addItem(withTitle: "Previous Split Pane", action: #selector(menuPrevPane), keyEquivalent: "[")
        let zoomPaneItem = NSMenuItem(title: "Toggle Pane Zoom", action: #selector(menuTogglePaneZoom), keyEquivalent: "\r")
        zoomPaneItem.keyEquivalentModifierMask = [.command, .shift]
        shellMenu.addItem(zoomPaneItem)
        let broadcastItem = NSMenuItem(title: "Toggle Broadcast Input", action: #selector(menuToggleBroadcast), keyEquivalent: "B")
        broadcastItem.keyEquivalentModifierMask = [.command, .shift]
        shellMenu.addItem(broadcastItem)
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
        let exposeItem = NSMenuItem(title: "Workspace Exposé", action: #selector(menuWorkspaceExpose), keyEquivalent: "O")
        exposeItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(exposeItem)
        viewMenu.addItem(withTitle: "Find in Terminal", action: #selector(menuToggleFind), keyEquivalent: "f")
        viewMenu.addItem(withTitle: "Previous Prompt", action: #selector(menuPrevPrompt), keyEquivalent: "")
        viewMenu.addItem(withTitle: "Next Prompt", action: #selector(menuNextPrompt), keyEquivalent: "")
        viewMenu.addItem(withTitle: "Toggle Focus Mode", action: #selector(menuToggleFocus), keyEquivalent: "")
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Increase Font Size", action: #selector(menuFontLarger), keyEquivalent: "+")
        viewMenu.addItem(withTitle: "Decrease Font Size", action: #selector(menuFontSmaller), keyEquivalent: "-")
        viewMenu.addItem(withTitle: "Reset Font Size", action: #selector(menuFontReset), keyEquivalent: "0")
        viewMenu.addItem(.separator())
        for i in 1...9 {
            let tabItem = NSMenuItem(title: "Select Tab \(i)", action: #selector(menuSelectTab(_:)), keyEquivalent: "\(i)")
            tabItem.tag = i - 1
            viewMenu.addItem(tabItem)
        }
        viewMenuItem.submenu = viewMenu

        // Diagnostics Menu
        let diagMenuItem = NSMenuItem()
        mainMenu.addItem(diagMenuItem)
        let diagMenu = NSMenu(title: "Diagnostics")
        diagMenu.addItem(withTitle: "System Doctor", action: #selector(menuOpenDoctor), keyEquivalent: "")
        diagMenu.addItem(withTitle: "Environment Inspector", action: #selector(menuOpenEnvInspector), keyEquivalent: "")
        diagMenuItem.submenu = diagMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func menuNewTab() { appState.openNewTab() }
    @objc private func menuDuplicateTab() { appState.duplicateActiveTab() }
    @objc private func menuSplitRight() { appState.splitFocusedPane(direction: .horizontal) }
    @objc private func menuSplitDown() { appState.splitFocusedPane(direction: .vertical) }
    @objc private func menuNextPane() { appState.focusNextPane(forward: true) }
    @objc private func menuPrevPane() { appState.focusNextPane(forward: false) }
    @objc private func menuTogglePaneZoom() { appState.togglePaneZoom() }
    @objc private func menuToggleBroadcast() { appState.toggleTabBroadcast() }
    @objc private func menuClosePane() {
        if let paneId = appState.focusedPaneId {
            appState.closePane(paneId)
        }
    }
    @objc private func menuToggleSidebar() { appState.toggleSidebar() }
    @objc private func menuCommandPalette() { appState.activeSheet = .commandPalette }
    @objc private func menuWorkspaceExpose() { appState.activeSheet = .expose }
    @objc private func menuToggleFind() { appState.showSearchBar.toggle() }
    @objc private func menuPrevPrompt() { appState.jumpPrompt(direction: -1) }
    @objc private func menuNextPrompt() { appState.jumpPrompt(direction: 1) }
    @objc private func menuToggleFocus() { appState.focusMode.toggle() }
    @objc private func menuFontLarger() { appState.adjustFontSize(delta: 1) }
    @objc private func menuFontSmaller() { appState.adjustFontSize(delta: -1) }
    @objc private func menuFontReset() { appState.resetFontSize() }
    @objc private func menuSelectTab(_ sender: NSMenuItem) { appState.selectTab(at: sender.tag) }
    @objc private func menuOpenSettings() { appState.activeSheet = .settings }
    @objc private func menuOpenDoctor() { appState.activeSheet = .doctor }
    @objc private func menuOpenEnvInspector() { appState.activeSheet = .environmentInspector() }

    private func createMenuBarLogoImage() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }

            // Crisp macOS menu bar terminal icon: filled rounded terminal card with punched-out `>_` prompt
            let boxRect = CGRect(x: 1.5, y: 2.5, width: 15.0, height: 13.0)
            let boxPath = CGPath(roundedRect: boxRect, cornerWidth: 3.0, cornerHeight: 3.0, transform: nil)
            ctx.addPath(boxPath)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()

            // Punch out `>` chevron and `_` cursor bar cleanly
            ctx.saveGState()
            ctx.setBlendMode(.destinationOut)
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setLineWidth(1.6)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)

            // `>`
            ctx.move(to: CGPoint(x: 4.8, y: 11.4))
            ctx.addLine(to: CGPoint(x: 7.7, y: 9.0))
            ctx.addLine(to: CGPoint(x: 4.8, y: 6.6))
            ctx.strokePath()

            // `_`
            ctx.move(to: CGPoint(x: 9.3, y: 6.6))
            ctx.addLine(to: CGPoint(x: 13.2, y: 6.6))
            ctx.strokePath()
            ctx.restoreGState()

            return true
        }
        image.isTemplate = true
        return image
    }
}
