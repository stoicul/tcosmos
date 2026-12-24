import AppKit
import Darwin
import Foundation
import SwiftUI

public enum ActiveSheet: Identifiable, Equatable {
    case doctor
    case environmentInspector(initialMode: EnvironmentBaseMode = .inherit, initialTab: EnvInspectorTab = .variables)
    case settings
    case commandPalette
    case expose
    case profileEditor(ShellProfile?)

    public var id: String {
        switch self {
        case .doctor: return "doctor"
        case .environmentInspector: return "environmentInspector"
        case .settings: return "settings"
        case .commandPalette: return "commandPalette"
        case .expose: return "expose"
        case .profileEditor(let p): return "profileEditor-\(p?.id ?? "new")"
        }
    }
}

public enum EnvInspectorTab: String, CaseIterable, Identifiable, Sendable {
    case variables = "Variables & Size"
    case pathAnalysis = "PATH Analysis"
    case compareModes = "Compare Modes"

    public var id: String { rawValue }
}

public struct PendingMultilinePaste: Identifiable, Equatable {
    public let id = UUID()
    public let paneId: String
    public let text: String
    public let lineCount: Int
}

public struct PromptJumpRequest: Equatable {
    public let paneId: String
    public let direction: Int // -1 = previous prompt, +1 = next prompt, 0 = exact targetRow
    public let targetRow: Int?
    public let nonce: Int
}

@MainActor
public final class AppState: ObservableObject {
    @Published public var profiles: [ShellProfile] = []
    @Published public var defaultProfileId: String?
    @Published public var workspaces: [Workspace] = []
    @Published public var activeWorkspaceId: String?
    @Published public var focusedPaneId: String? {
        didSet {
            if let focusedPaneId, sessions[focusedPaneId]?.unreadActivity == true {
                sessions[focusedPaneId]?.unreadActivity = false
            }
        }
    }
    @Published public var sessions: [String: LiveTerminalSession] = [:]
    @Published public var settings: AppSettings
    @Published public var diagnosticEvents: [DiagnosticEvent] = []
    @Published public var recentFailureReports: [LaunchFailureReport] = []
    @Published public var activeSheet: ActiveSheet?
    @Published public var focusMode: Bool = false
    @Published public var zoomedPaneByTabId: [String: String] = [:]
    @Published public var broadcastPaneIdsByTabId: [String: Set<String>] = [:]
    @Published public var bannerDismissed: Bool = false
    @Published public var searchQuery: String = ""
    @Published public var showSearchBar: Bool = false
    @Published public var pendingMultilinePaste: PendingMultilinePaste?
    @Published public var promptJumpRequest: PromptJumpRequest?
    @Published public var updateStatus: UpdateStatus = .idle
    @Published public var isAppActive: Bool = true
    @Published public var isAppVisible: Bool = true

    public let storage = StorageService()
    public let updateService = UpdateService()
    private var profilesDoc: ProfilesDocument
    private var cwdTimer: Timer?
    private var processTimer: Timer?
    private var processPollTick: UInt64 = 0
    private var sleepTimer: Timer?
    private var updateTimer: Timer?
    private var updateTask: Task<Void, Never>?
    private var lastOutputActivityMarkByPane: [String: TimeInterval] = [:]
    public var tabLastActiveAt: [String: Date] = [:]
    public var onSettingsChanged: ((AppSettings) -> Void)?

    public init() {
        self.settings = storage.loadSettings()
        self.profilesDoc = storage.loadProfiles()
        recordDiagnostic(
            category: "AppStart",
            level: .info,
            message: "tCosmos macOS initialized"
        )
    }

    public func bootstrap() {
        refreshProfiles()
        let savedWorkspaces = storage.loadWorkspaces()

        if settings.restoreWorkspaceOnStart && !savedWorkspaces.workspaces.isEmpty {
            workspaces = savedWorkspaces.workspaces
            activeWorkspaceId = savedWorkspaces.activeWorkspaceId ?? workspaces.first?.id
        } else {
            let ws = createDefaultWorkspace()
            workspaces = [ws]
            activeWorkspaceId = ws.id
            persistWorkspaces()
        }

        let now = Date()
        for ws in workspaces {
            for t in ws.tabs {
                tabLastActiveAt[t.tabId] = now
            }
        }

        if let tab = activeTab {
            focusedPaneId = tab.layout.allPaneIds.first
            ensureSessionsStarted(for: tab.layout)
        }

        cwdTimer?.invalidate()
        let nextCwdTimer = Timer.scheduledTimer(withTimeInterval: 15.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAllLiveCwds()
                self?.persistWorkspaces()
            }
        }
        nextCwdTimer.tolerance = 3.0
        cwdTimer = nextCwdTimer

        processTimer?.invalidate()
        let nextProcessTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAllForegroundProcesses()
            }
        }
        nextProcessTimer.tolerance = 0.4
        processTimer = nextProcessTimer

        sleepTimer?.invalidate()
        let nextSleepTimer = Timer.scheduledTimer(withTimeInterval: 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.sleepIdleTabsIfNeeded()
            }
        }
        nextSleepTimer.tolerance = 10.0
        sleepTimer = nextSleepTimer

        // Check for new GitHub Releases shortly after launch, then every 10 minutes.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            self?.checkForUpdates(manual: false)
        }
        updateTimer?.invalidate()
        let nextUpdateTimer = Timer.scheduledTimer(withTimeInterval: 600.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkForUpdates(manual: false)
            }
        }
        nextUpdateTimer.tolerance = 60.0
        updateTimer = nextUpdateTimer
    }

    public func updateAppLifecycle(isActive: Bool? = nil, isVisible: Bool? = nil) {
        let wasVisible = isAppVisible
        let wasActive = isAppActive
        if let isActive, isAppActive != isActive {
            isAppActive = isActive
        }
        if let isVisible, isAppVisible != isVisible {
            isAppVisible = isVisible
        }
        if (isAppVisible && !wasVisible) || (isAppActive && !wasActive) {
            refreshActiveTabContext()
        }
    }

    private func refreshActiveTabContext() {
        guard let tab = activeTab else { return }
        for paneId in tab.layout.allPaneIds {
            guard let session = sessions[paneId], session.state == .running else { continue }
            session.refreshForegroundProcess(includeActivityClassification: settings.showTabActivityIndicators)
            session.refreshGitStatus()
        }
    }

    public var currentAppVersion: String {
        UpdateService.currentVersion
    }

    public func checkForUpdates(manual: Bool = false) {
        if updateStatus.isBusy { return }
        if !manual, case .available = updateStatus {
            // Still refresh silently in case a newer release was published, without flashing checking state.
        } else if manual {
            updateStatus = .checking
        }

        let service = updateService
        Task { [weak self] in
            do {
                let release = try await service.checkForUpdate(force: manual)
                await MainActor.run {
                    guard let self else { return }
                    if case .downloading = self.updateStatus { return }
                    if case .installing = self.updateStatus { return }
                    if let release {
                        self.updateStatus = .available(release)
                        self.recordDiagnostic(
                            category: "Updater",
                            level: .info,
                            message: "Update available: \(release.tagName) (current v\(UpdateService.currentVersion))"
                        )
                    } else if manual || !self.isUpdateAvailableState {
                        self.updateStatus = .upToDate(checkedAt: Date())
                    }
                }
            } catch {
                await MainActor.run {
                    guard let self else { return }
                    if manual {
                        self.updateStatus = .failed(message: error.localizedDescription, release: nil)
                    }
                    self.recordDiagnostic(
                        category: "Updater",
                        level: .warn,
                        message: "Update check failed: \(error.localizedDescription)"
                    )
                }
            }
        }
    }

    private var isUpdateAvailableState: Bool {
        if case .available = updateStatus { return true }
        return false
    }

    public func installAvailableUpdate() {
        guard let release = updateStatus.availableRelease else { return }
        if case .downloading = updateStatus { return }
        if case .installing = updateStatus { return }

        updateTask?.cancel()
        updateStatus = .downloading(release, progress: 0.0)
        let service = updateService

        updateTask = Task { [weak self] in
            guard let self else { return }
            do {
                let onProgress: @Sendable (Double?) -> Void = { [weak self] progress in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if case .downloading(let rel, _) = self.updateStatus {
                            self.updateStatus = .downloading(rel, progress: progress)
                        }
                    }
                }
                let (workDir, newAppURL) = try await service.downloadUpdate(release, onProgress: onProgress)

                self.updateStatus = .installing(release)
                self.recordDiagnostic(
                    category: "Updater",
                    level: .info,
                    message: "Installing \(release.tagName) and restarting..."
                )

                try await service.launchInstallerAndExit(
                    workDir: workDir,
                    newAppURL: newAppURL
                ) { [weak self] in
                    self?.refreshAllLiveCwds()
                    self?.persistWorkspaces()
                }
            } catch {
                self.updateStatus = .failed(message: error.localizedDescription, release: release)
                self.recordDiagnostic(
                    category: "Updater",
                    level: .error,
                    message: "Update install failed: \(error.localizedDescription)"
                )
            }
        }
    }

    public var activeWorkspace: Workspace? {
        workspaces.first { $0.id == activeWorkspaceId }
    }

    public var activeTab: WorkspaceTab? {
        guard let ws = activeWorkspace else { return nil }
        return ws.tabs.first { $0.tabId == ws.activeTabId } ?? ws.tabs.first
    }

    public var focusedSession: LiveTerminalSession? {
        guard let paneId = focusedPaneId else { return nil }
        return sessions[paneId]
    }

    public var focusedPaneConfig: TerminalPaneConfig? {
        guard let paneId = focusedPaneId, let tab = activeTab else { return nil }
        return tab.layout.findPane(paneId)
    }

    public func refreshProfiles() {
        profilesDoc = storage.loadProfiles()
        profiles = ShellDiscoveryService.resolveAllProfiles(doc: profilesDoc)
        defaultProfileId = ShellDiscoveryService.chooseDefaultProfile(
            from: profiles,
            configuredDefaultId: profilesDoc.defaultProfileId
        )?.id
    }

    public func openNewTab(profileId: String? = nil, cwd: String? = nil, themeId: String? = nil) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }) else { return }
        let targetProfileId = profileId ?? workspaces[wsIdx].defaultProfileId ?? defaultProfileId ?? profiles.first?.id ?? "local.zsh"
        let profile = profiles.first { $0.id == targetProfileId }

        let inheritedCwd = cwd ?? focusedSession?.cwd.path ?? workspaces[wsIdx].defaultCwd
        let resolvedTheme: String? = {
            if let themeId, !themeId.isEmpty { return themeId }
            if let pTheme = profile?.themeId, pTheme != "default", !pTheme.isEmpty { return pTheme }
            return nil
        }()

        let paneConfig = TerminalPaneConfig(
            profileId: targetProfileId,
            title: profile?.name,
            cwd: inheritedCwd,
            themeId: resolvedTheme
        )
        let accentHex = resolvedTheme.map { TerminalThemePreset.preset(for: $0).accent.hexString }
            ?? profile?.resolvedAccentHex
            ?? TerminalThemePreset.preset(for: settings.themeId).accent.hexString

        let resolvedTitle = Self.folderDisplayName(
            for: inheritedCwd ?? ShellDiscoveryService.currentUserInfo().homeDirectory
        ) ?? profile?.name ?? "Terminal"
        let tab = WorkspaceTab(
            title: resolvedTitle,
            colorHex: accentHex,
            layout: .terminal(paneConfig)
        )
        workspaces[wsIdx].tabs.append(tab)
        workspaces[wsIdx].activeTabId = tab.tabId
        workspaces[wsIdx].updatedAt = Date()
        tabLastActiveAt[tab.tabId] = Date()
        focusedPaneId = paneConfig.paneId
        persistWorkspaces()
        startSession(for: paneConfig)
    }

    public func selectTab(_ tabId: String) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }) else { return }
        workspaces[wsIdx].activeTabId = tabId
        tabLastActiveAt[tabId] = Date()
        if let tab = workspaces[wsIdx].tabs.first(where: { $0.tabId == tabId }) {
            for pid in tab.layout.allPaneIds {
                if sessions[pid]?.unreadActivity == true {
                    sessions[pid]?.unreadActivity = false
                }
            }
            focusedPaneId = tab.layout.allPaneIds.first
            ensureSessionsStarted(for: tab.layout)
            refreshActiveTabContext()
        }
        persistWorkspaces()
    }

    public func selectTab(at index: Int) {
        guard let ws = activeWorkspace, index >= 0, index < ws.tabs.count else { return }
        selectTab(ws.tabs[index].tabId)
    }

    public func duplicateActiveTab() {
        guard let tab = activeTab else { return }
        duplicateTab(tab.tabId)
    }

    public func duplicateTab(_ tabId: String) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }),
              let sourceTab = workspaces[wsIdx].tabs.first(where: { $0.tabId == tabId }) else {
            return
        }
        var liveCwds: [String: String] = [:]
        for pid in sourceTab.layout.allPaneIds {
            if let path = sessions[pid]?.cwd.path {
                liveCwds[pid] = path
            }
        }
        let clonedLayout = sourceTab.layout.cloningWithFreshIds(liveCwds: liveCwds)
        let clonedTab = WorkspaceTab(
            title: sourceTab.title,
            customTitle: sourceTab.customTitle,
            colorHex: sourceTab.colorHex,
            pinned: false,
            layout: clonedLayout
        )
        workspaces[wsIdx].tabs.append(clonedTab)
        workspaces[wsIdx].activeTabId = clonedTab.tabId
        workspaces[wsIdx].updatedAt = Date()
        tabLastActiveAt[clonedTab.tabId] = Date()
        focusedPaneId = clonedLayout.allPaneIds.first
        persistWorkspaces()
        ensureSessionsStarted(for: clonedLayout)
    }

    public func reorderTabs(fromIndex: Int, toIndex: Int) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }) else { return }
        let count = workspaces[wsIdx].tabs.count
        guard fromIndex >= 0, fromIndex < count, toIndex >= 0, toIndex < count, fromIndex != toIndex else { return }
        let moved = workspaces[wsIdx].tabs.remove(at: fromIndex)
        workspaces[wsIdx].tabs.insert(moved, at: toIndex)
        persistWorkspaces()
    }

    public func splitFocusedPane(direction: SplitDirection, profileId: String? = nil, themeId: String? = nil) {
        guard let paneId = focusedPaneId else { return }
        splitPane(paneId, direction: direction, profileId: profileId, themeId: themeId)
    }

    public func splitPane(_ paneId: String, direction: SplitDirection, profileId: String? = nil, themeId: String? = nil) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }),
              let tabIdx = workspaces[wsIdx].tabs.firstIndex(where: { $0.layout.allPaneIds.contains(paneId) }) else {
            return
        }
        let existingConfig = workspaces[wsIdx].tabs[tabIdx].layout.findPane(paneId)
        let targetProfileId = profileId ?? existingConfig?.profileId ?? defaultProfileId ?? "local.zsh"
        let profile = profiles.first { $0.id == targetProfileId }
        let inheritedCwd = sessions[paneId]?.cwd.path ?? existingConfig?.cwd
        let inheritedTheme: String? = {
            if let themeId { return themeId }
            if let existingTheme = existingConfig?.themeId { return existingTheme }
            if let pTheme = profile?.themeId, pTheme != "default", !pTheme.isEmpty { return pTheme }
            return nil
        }()
        let newPane = TerminalPaneConfig(
            profileId: targetProfileId,
            title: profile?.name,
            cwd: inheritedCwd,
            themeId: inheritedTheme,
            textColorHex: existingConfig?.textColorHex
        )
        workspaces[wsIdx].tabs[tabIdx].layout = workspaces[wsIdx].tabs[tabIdx].layout.splitting(
            paneId: paneId,
            direction: direction,
            newPane: newPane
        )
        let tabId = workspaces[wsIdx].tabs[tabIdx].tabId
        zoomedPaneByTabId.removeValue(forKey: tabId)
        workspaces[wsIdx].updatedAt = Date()
        tabLastActiveAt[tabId] = Date()
        focusedPaneId = newPane.paneId
        persistWorkspaces()
        startSession(for: newPane)
    }

    public var activeZoomedPaneId: String? {
        guard let tab = activeTab else { return nil }
        guard tab.layout.allPaneIds.count > 1,
              let zoomed = zoomedPaneByTabId[tab.tabId],
              tab.layout.allPaneIds.contains(zoomed) else {
            return nil
        }
        return zoomed
    }

    public func isPaneZoomed(_ paneId: String) -> Bool {
        activeZoomedPaneId == paneId
    }

    public func togglePaneZoom(_ paneId: String? = nil) {
        guard let tab = activeTab else { return }
        let paneIds = tab.layout.allPaneIds
        guard paneIds.count > 1 else {
            zoomedPaneByTabId.removeValue(forKey: tab.tabId)
            return
        }
        let targetId = paneId ?? focusedPaneId ?? paneIds.first
        guard let targetId, paneIds.contains(targetId) else { return }

        if zoomedPaneByTabId[tab.tabId] == targetId {
            zoomedPaneByTabId.removeValue(forKey: tab.tabId)
        } else {
            zoomedPaneByTabId[tab.tabId] = targetId
            focusedPaneId = targetId
        }
    }

    public func clearPaneZoom(forTab tabId: String? = nil) {
        if let tabId = tabId ?? activeTab?.tabId {
            zoomedPaneByTabId.removeValue(forKey: tabId)
        }
    }

    public func jumpPrompt(direction: Int, paneId: String? = nil, targetRow: Int? = nil) {
        guard let targetPaneId = paneId ?? focusedPaneId else { return }
        let nextNonce = (promptJumpRequest?.nonce ?? 0) + 1
        promptJumpRequest = PromptJumpRequest(
            paneId: targetPaneId,
            direction: direction,
            targetRow: targetRow,
            nonce: nextNonce
        )
    }

    public func focusNextPane(forward: Bool = true) {
        guard let tab = activeTab else { return }
        let ids = tab.layout.allPaneIds
        guard ids.count > 1, let current = focusedPaneId, let idx = ids.firstIndex(of: current) else {
            focusedPaneId = ids.first
            return
        }
        let nextIdx = forward ? (idx + 1) % ids.count : (idx - 1 + ids.count) % ids.count
        focusedPaneId = ids[nextIdx]
    }

    public func shouldConfirmClose(paneIds: [String]) -> Bool {
        for pid in paneIds {
            let session = sessions[pid]
            let policy = session?.profile.closePolicy ?? settings.defaultClosePolicy
            let isActive = session?.state == .running || session?.state == .starting
            if policy == .alwaysConfirm || (policy == .confirmIfActive && isActive) {
                return true
            }
        }
        return false
    }

    public func confirmCloseAlert(message: String, detail: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = detail
        alert.addButton(withTitle: "Close")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    public func closePane(_ paneId: String, skipConfirmation: Bool = false) {
        if !skipConfirmation && shouldConfirmClose(paneIds: [paneId]) {
            let name = sessions[paneId]?.profile.name ?? "terminal"
            guard confirmCloseAlert(
                message: "Close active \(name) session?",
                detail: "Closing this pane will terminate its running shell process."
            ) else {
                return
            }
        }

        if let session = sessions[paneId] {
            session.close(force: false)
            sessions.removeValue(forKey: paneId)
        }
        ShellIntegrationService.removeHistoryFiles(forPaneId: paneId)
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }),
              let tabIdx = workspaces[wsIdx].tabs.firstIndex(where: { $0.layout.allPaneIds.contains(paneId) }) else {
            return
        }
        if let remaining = workspaces[wsIdx].tabs[tabIdx].layout.removing(paneId: paneId) {
            workspaces[wsIdx].tabs[tabIdx].layout = remaining
            let tabId = workspaces[wsIdx].tabs[tabIdx].tabId
            if remaining.allPaneIds.count <= 1 || zoomedPaneByTabId[tabId] == paneId {
                zoomedPaneByTabId.removeValue(forKey: tabId)
            }
            if var bSet = broadcastPaneIdsByTabId[tabId] {
                bSet.remove(paneId)
                if bSet.count <= 1 {
                    broadcastPaneIdsByTabId.removeValue(forKey: tabId)
                } else {
                    broadcastPaneIdsByTabId[tabId] = bSet
                }
            }
            if focusedPaneId == paneId {
                focusedPaneId = remaining.allPaneIds.first
            }
        } else {
            let removedTabId = workspaces[wsIdx].tabs[tabIdx].tabId
            zoomedPaneByTabId.removeValue(forKey: removedTabId)
            broadcastPaneIdsByTabId.removeValue(forKey: removedTabId)
            workspaces[wsIdx].tabs.remove(at: tabIdx)
            if workspaces[wsIdx].tabs.isEmpty {
                let fallback = createTabConfig(profileId: defaultProfileId ?? "local.zsh")
                let tab = WorkspaceTab(
                    title: fallback.title ?? "Terminal",
                    colorHex: profiles.first(where: { $0.id == fallback.profileId })?.resolvedAccentHex,
                    layout: .terminal(fallback)
                )
                workspaces[wsIdx].tabs.append(tab)
                workspaces[wsIdx].activeTabId = tab.tabId
                focusedPaneId = fallback.paneId
                startSession(for: fallback)
            } else {
                let nextTab = workspaces[wsIdx].tabs[max(0, tabIdx - 1)]
                workspaces[wsIdx].activeTabId = nextTab.tabId
                focusedPaneId = nextTab.layout.allPaneIds.first
                ensureSessionsStarted(for: nextTab.layout)
            }
        }
        persistWorkspaces()
    }

    public func closeTab(_ tabId: String, skipConfirmation: Bool = false) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }),
              let tab = workspaces[wsIdx].tabs.first(where: { $0.tabId == tabId }) else {
            return
        }
        let paneIds = tab.layout.allPaneIds
        if !skipConfirmation && shouldConfirmClose(paneIds: paneIds) {
            guard confirmCloseAlert(
                message: "Close tab \"\(tab.title)\"?",
                detail: "Closing this tab will terminate its active shell session(s)."
            ) else {
                return
            }
        }

        for pid in paneIds {
            if let session = sessions.removeValue(forKey: pid) {
                session.close(force: false)
            }
            ShellIntegrationService.removeHistoryFiles(forPaneId: pid)
        }
        zoomedPaneByTabId.removeValue(forKey: tabId)
        broadcastPaneIdsByTabId.removeValue(forKey: tabId)
        tabLastActiveAt.removeValue(forKey: tabId)
        workspaces[wsIdx].tabs.removeAll { $0.tabId == tabId }
        if workspaces[wsIdx].tabs.isEmpty {
            openNewTab()
        } else {
            let next = workspaces[wsIdx].tabs.last
            workspaces[wsIdx].activeTabId = next?.tabId
            focusedPaneId = next?.layout.allPaneIds.first
            if let layout = next?.layout {
                ensureSessionsStarted(for: layout)
            }
            persistWorkspaces()
        }
    }

    public func closeOtherTabs(keeping tabId: String) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }) else { return }
        let tabsToClose = workspaces[wsIdx].tabs.filter { $0.tabId != tabId && !$0.pinned }
        guard !tabsToClose.isEmpty else { return }
        let allPanes = tabsToClose.flatMap { $0.layout.allPaneIds }
        if shouldConfirmClose(paneIds: allPanes) {
            guard confirmCloseAlert(
                message: "Close \(tabsToClose.count) other unpinned tab(s)?",
                detail: "Active shell sessions in those tabs will be terminated."
            ) else {
                return
            }
        }
        for t in tabsToClose {
            for pid in t.layout.allPaneIds {
                sessions.removeValue(forKey: pid)?.close(force: false)
                ShellIntegrationService.removeHistoryFiles(forPaneId: pid)
            }
        }
        workspaces[wsIdx].tabs.removeAll { $0.tabId != tabId && !$0.pinned }
        if workspaces[wsIdx].tabs.contains(where: { $0.tabId == tabId }) {
            selectTab(tabId)
        }
        persistWorkspaces()
    }

    public func togglePinTab(_ tabId: String) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }),
              let tabIdx = workspaces[wsIdx].tabs.firstIndex(where: { $0.tabId == tabId }) else { return }
        workspaces[wsIdx].tabs[tabIdx].pinned.toggle()
        persistWorkspaces()
    }

    public func renameTab(_ tabId: String, newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }),
              let tabIdx = workspaces[wsIdx].tabs.firstIndex(where: { $0.tabId == tabId }) else { return }
        workspaces[wsIdx].tabs[tabIdx].title = trimmed
        workspaces[wsIdx].tabs[tabIdx].customTitle = true
        persistWorkspaces()
    }

    public func setPaneTheme(_ paneId: String, themeId: String?) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }),
              let tabIdx = workspaces[wsIdx].tabs.firstIndex(where: { $0.layout.allPaneIds.contains(paneId) }) else {
            return
        }
        workspaces[wsIdx].tabs[tabIdx].layout = workspaces[wsIdx].tabs[tabIdx].layout.updatingPane(paneId) { pane in
            pane.themeId = themeId
        }
        if let themeId {
            workspaces[wsIdx].tabs[tabIdx].colorHex = TerminalThemePreset.preset(for: themeId).accent.hexString
        }
        persistWorkspaces()
    }

    public func setPaneTextColor(_ paneId: String, hex: String?) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }),
              let tabIdx = workspaces[wsIdx].tabs.firstIndex(where: { $0.layout.allPaneIds.contains(paneId) }) else {
            return
        }
        workspaces[wsIdx].tabs[tabIdx].layout = workspaces[wsIdx].tabs[tabIdx].layout.updatingPane(paneId) { pane in
            pane.textColorHex = hex
        }
        persistWorkspaces()
    }

    public func setTabTheme(_ tabId: String, themeId: String?) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }),
              let tabIdx = workspaces[wsIdx].tabs.firstIndex(where: { $0.tabId == tabId }) else {
            return
        }
        workspaces[wsIdx].tabs[tabIdx].layout = workspaces[wsIdx].tabs[tabIdx].layout.updatingAllPanes { pane in
            pane.themeId = themeId
        }
        if let themeId {
            workspaces[wsIdx].tabs[tabIdx].colorHex = TerminalThemePreset.preset(for: themeId).accent.hexString
        }
        persistWorkspaces()
    }

    public func setTabColor(_ tabId: String, colorHex: String?) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }),
              let tabIdx = workspaces[wsIdx].tabs.firstIndex(where: { $0.tabId == tabId }) else {
            return
        }
        workspaces[wsIdx].tabs[tabIdx].colorHex = colorHex
        persistWorkspaces()
    }

    public func updateSplitRatio(splitId: String, ratio: Double) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }),
              let tabIdx = workspaces[wsIdx].tabs.firstIndex(where: { $0.tabId == activeTab?.tabId }) else { return }
        workspaces[wsIdx].tabs[tabIdx].layout = workspaces[wsIdx].tabs[tabIdx].layout.updatingRatio(
            splitId: splitId,
            ratio: ratio
        )
        persistWorkspaces()
    }

    public func selectWorkspace(_ workspaceId: String) {
        activeWorkspaceId = workspaceId
        if let tab = activeTab {
            tabLastActiveAt[tab.tabId] = Date()
            focusedPaneId = tab.layout.allPaneIds.first
            ensureSessionsStarted(for: tab.layout)
            refreshActiveTabContext()
        }
        persistWorkspaces()
    }

    public func focusPaneLocation(workspaceId: String, tabId: String, paneId: String) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == workspaceId }),
              let tab = workspaces[wsIdx].tabs.first(where: { $0.tabId == tabId }) else {
            return
        }
        activeWorkspaceId = workspaceId
        workspaces[wsIdx].activeTabId = tabId
        tabLastActiveAt[tabId] = Date()
        ensureSessionsStarted(for: tab.layout)
        focusedPaneId = tab.layout.allPaneIds.contains(paneId) ? paneId : tab.layout.allPaneIds.first
        persistWorkspaces()
    }

    public func createWorkspace(name: String, defaultCwd: String? = nil, colorHex: String? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let pane = createTabConfig(profileId: defaultProfileId ?? "local.zsh", cwd: defaultCwd)
        let tab = WorkspaceTab(
            title: pane.title ?? "Terminal",
            colorHex: profiles.first(where: { $0.id == pane.profileId })?.resolvedAccentHex,
            layout: .terminal(pane)
        )
        let autoColor = Workspace.folderColorPalette[workspaces.count % Workspace.folderColorPalette.count].hex
        let ws = Workspace(
            name: trimmed,
            colorHex: colorHex ?? autoColor,
            defaultCwd: defaultCwd,
            defaultProfileId: defaultProfileId,
            tabs: [tab],
            activeTabId: tab.tabId
        )
        workspaces.append(ws)
        activeWorkspaceId = ws.id
        tabLastActiveAt[tab.tabId] = Date()
        focusedPaneId = pane.paneId
        persistWorkspaces()
        startSession(for: pane)
    }

    public func renameWorkspace(_ workspaceId: String, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = workspaces.firstIndex(where: { $0.id == workspaceId }) else { return }
        workspaces[idx].name = trimmed
        workspaces[idx].updatedAt = Date()
        persistWorkspaces()
    }

    public func setWorkspaceColor(_ workspaceId: String, colorHex: String?) {
        guard let idx = workspaces.firstIndex(where: { $0.id == workspaceId }) else { return }
        workspaces[idx].colorHex = colorHex
        workspaces[idx].updatedAt = Date()
        persistWorkspaces()
    }

    public func deleteWorkspace(_ workspaceId: String) {
        guard workspaces.count > 1,
              let idx = workspaces.firstIndex(where: { $0.id == workspaceId }) else { return }
        let removed = workspaces.remove(at: idx)
        for tab in removed.tabs {
            tabLastActiveAt.removeValue(forKey: tab.tabId)
            for pid in tab.layout.allPaneIds {
                sessions.removeValue(forKey: pid)?.close(force: false)
                ShellIntegrationService.removeHistoryFiles(forPaneId: pid)
            }
        }
        if activeWorkspaceId == workspaceId {
            activeWorkspaceId = workspaces.first?.id
            if let tab = activeTab {
                focusedPaneId = tab.layout.allPaneIds.first
                ensureSessionsStarted(for: tab.layout)
            }
        }
        persistWorkspaces()
    }

    public func recoverPane(_ paneId: String, mode: RecoveryMode) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }),
              let tabIdx = workspaces[wsIdx].tabs.firstIndex(where: { $0.layout.allPaneIds.contains(paneId) }),
              var config = workspaces[wsIdx].tabs[tabIdx].layout.findPane(paneId) else {
            return
        }
        if case .alternateProfile(let altId) = mode {
            let altProfile = profiles.first { $0.id == altId }
            config.profileId = altId
            config.title = altProfile?.name ?? config.title
            workspaces[wsIdx].tabs[tabIdx].layout = workspaces[wsIdx].tabs[tabIdx].layout.updatingPane(paneId) { pane in
                pane.profileId = altId
                pane.title = altProfile?.name
            }
            persistWorkspaces()
        }
        sessions[paneId]?.close(force: true)
        sessions.removeValue(forKey: paneId)
        markTabActive(containingPaneId: paneId)
        startSession(for: config, recoveryMode: mode)
    }

    public func restartPane(_ paneId: String) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }),
              let tab = workspaces[wsIdx].tabs.first(where: { $0.layout.allPaneIds.contains(paneId) }),
              var config = tab.layout.findPane(paneId) else {
            return
        }
        if let liveCwd = sessions[paneId]?.cwd.path {
            config.cwd = liveCwd
        }
        sessions[paneId]?.close(force: true)
        sessions.removeValue(forKey: paneId)
        markTabActive(containingPaneId: paneId)
        startSession(for: config, recoveryMode: nil)
    }

    public func saveProfile(_ profile: ShellProfile, setAsDefault: Bool) {
        var doc = storage.loadProfiles()
        if profile.isBuiltin {
            doc.overrides[profile.id] = ProfileOverride(
                name: profile.name,
                args: profile.args,
                defaultCwd: profile.defaultCwd,
                clearDefaultCwd: profile.defaultCwd == nil,
                envMode: profile.envMode,
                envOverlays: profile.envOverlays,
                themeId: profile.themeId,
                accentColorHex: profile.accentColorHex,
                closePolicy: profile.closePolicy
            )
        } else {
            if let idx = doc.customProfiles.firstIndex(where: { $0.id == profile.id }) {
                doc.customProfiles[idx] = profile
            } else {
                doc.customProfiles.append(profile)
            }
        }
        if setAsDefault {
            doc.defaultProfileId = profile.id
        } else if doc.defaultProfileId == profile.id {
            doc.defaultProfileId = nil
        }
        storage.saveProfiles(doc)
        refreshProfiles()
    }

    public func deleteProfile(_ profileId: String) {
        var doc = storage.loadProfiles()
        if doc.overrides.removeValue(forKey: profileId) != nil {
            storage.saveProfiles(doc)
            refreshProfiles()
            return
        }
        doc.customProfiles.removeAll { $0.id == profileId }
        if doc.defaultProfileId == profileId {
            doc.defaultProfileId = nil
        }
        storage.saveProfiles(doc)
        refreshProfiles()
    }

    public func setDefaultProfile(_ profileId: String) {
        var doc = storage.loadProfiles()
        doc.defaultProfileId = profileId
        storage.saveProfiles(doc)
        refreshProfiles()
    }

    public func updateSettings(_ newSettings: AppSettings) {
        settings = newSettings
        storage.saveSettings(newSettings)
        onSettingsChanged?(newSettings)
    }

    public func adjustFontSize(delta: Double) {
        var updated = settings
        updated.fontSize = min(28, max(9, updated.fontSize + delta))
        updateSettings(updated)
    }

    public func resetFontSize() {
        var updated = settings
        updated.fontSize = 11
        updateSettings(updated)
    }

    public func toggleSidebar() {
        var updated = settings
        updated.showSidebar.toggle()
        updateSettings(updated)
    }

    public func requestMultilinePaste(paneId: String, text: String) {
        let lines = text.components(separatedBy: .newlines).count
        pendingMultilinePaste = PendingMultilinePaste(paneId: paneId, text: text, lineCount: lines)
    }

    public func confirmPendingMultilinePaste() {
        guard let pending = pendingMultilinePaste else { return }
        pendingMultilinePaste = nil
        guard let session = sessions[pending.paneId] else { return }
        if session.buffer.bracketedPaste {
            sendInputText("\u{1B}[200~\(pending.text)\u{1B}[201~", fromPaneId: pending.paneId)
        } else {
            sendInputText(pending.text, fromPaneId: pending.paneId)
        }
    }

    public var activeBroadcastPaneIds: Set<String> {
        guard let tab = activeTab else { return [] }
        let allIds = Set(tab.layout.allPaneIds)
        guard allIds.count > 1, let synced = broadcastPaneIdsByTabId[tab.tabId] else { return [] }
        let valid = synced.intersection(allIds)
        return valid.count > 1 ? valid : []
    }

    public func isPaneBroadcasting(_ paneId: String) -> Bool {
        activeBroadcastPaneIds.contains(paneId)
    }

    public func toggleTabBroadcast() {
        guard let tab = activeTab else { return }
        let ids = tab.layout.allPaneIds
        guard ids.count > 1 else {
            broadcastPaneIdsByTabId.removeValue(forKey: tab.tabId)
            return
        }
        if activeBroadcastPaneIds.isEmpty {
            broadcastPaneIdsByTabId[tab.tabId] = Set(ids)
        } else {
            broadcastPaneIdsByTabId.removeValue(forKey: tab.tabId)
        }
    }

    public func togglePaneBroadcast(_ paneId: String) {
        guard let tab = activeTab else { return }
        let allIds = tab.layout.allPaneIds
        guard allIds.count > 1, allIds.contains(paneId) else {
            broadcastPaneIdsByTabId.removeValue(forKey: tab.tabId)
            return
        }
        let current = activeBroadcastPaneIds
        if current.isEmpty {
            broadcastPaneIdsByTabId[tab.tabId] = Set(allIds)
            return
        }
        var next = current
        if next.contains(paneId) {
            next.remove(paneId)
        } else {
            next.insert(paneId)
        }
        if next.count <= 1 {
            broadcastPaneIdsByTabId.removeValue(forKey: tab.tabId)
        } else {
            broadcastPaneIdsByTabId[tab.tabId] = next
        }
    }

    public func sendInputData(_ data: Data, fromPaneId paneId: String) {
        guard !data.isEmpty else { return }
        markTabActive(containingPaneId: paneId)
        let targets = broadcastTargets(fromPaneId: paneId)
        for targetId in targets {
            sessions[targetId]?.write(data: data)
        }
    }

    public func sendInputText(_ text: String, fromPaneId paneId: String) {
        guard let data = text.data(using: .utf8), !data.isEmpty else { return }
        sendInputData(data, fromPaneId: paneId)
    }

    private func broadcastTargets(fromPaneId paneId: String) -> [String] {
        for ws in workspaces {
            for tab in ws.tabs {
                let ids = tab.layout.allPaneIds
                if ids.contains(paneId) {
                    if ids.count > 1,
                       let synced = broadcastPaneIdsByTabId[tab.tabId]?.intersection(Set(ids)),
                       synced.count > 1,
                       synced.contains(paneId) {
                        return ids.filter { synced.contains($0) }
                    }
                    return [paneId]
                }
            }
        }
        return [paneId]
    }

    public func buildDoctorReport() -> DoctorReport {
        var sysInfo = utsname()
        uname(&sysInfo)
        let arch = withUnsafePointer(to: &sysInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        let osVer = ProcessInfo.processInfo.operatingSystemVersionString
        let statuses = profiles.map { p in
            DoctorProfileStatus(
                id: p.id,
                name: p.name,
                shell: p.shell,
                available: p.available,
                executable: p.executablePath,
                version: p.version,
                unavailableReason: p.unavailableReason
            )
        }
        return DoctorReport(
            appName: "tCosmos (macOS)",
            appVersion: UpdateService.currentVersion,
            generatedAt: Date(),
            osVersion: "macOS \(osVer)",
            architecture: arch,
            ptySupported: true,
            procCwdSupported: true,
            profiles: statuses,
            recentEvents: Array(diagnosticEvents.suffix(80).reversed()),
            notes: [
                "Doctor checks are strictly read-only and never modify ~/.zshrc, ~/.bash_profile, or system paths.",
                "Non-intrusive shell integration (ZDOTDIR / XDG_DATA_DIRS / --init-file) runs from Application Support when enabled.",
                "Live working directory tracking uses OSC 7 when emitted by shells and libproc fallback otherwise."
            ]
        )
    }

    public func persistWorkspaces() {
        let doc = WorkspacesDocument(
            schemaVersion: 1,
            activeWorkspaceId: activeWorkspaceId,
            workspaces: workspaces
        )
        storage.saveWorkspaces(doc)
    }

    public func shutdownAllSessions() {
        cwdTimer?.invalidate()
        cwdTimer = nil
        processTimer?.invalidate()
        processTimer = nil
        sleepTimer?.invalidate()
        sleepTimer = nil
        updateTimer?.invalidate()
        updateTimer = nil
        for session in sessions.values {
            session.close(force: false)
        }
        persistWorkspaces()
    }

    private func createDefaultWorkspace() -> Workspace {
        let pid = defaultProfileId ?? profiles.first?.id ?? "local.zsh"
        let homeDir = ShellDiscoveryService.currentUserInfo().homeDirectory
        let pane = createTabConfig(profileId: pid, cwd: homeDir)
        let profile = profiles.first { $0.id == pid }
        let tab = WorkspaceTab(
            title: Self.folderDisplayName(for: pane.cwd ?? homeDir) ?? pane.title ?? "Terminal",
            colorHex: profile?.resolvedAccentHex,
            layout: .terminal(pane)
        )
        return Workspace(
            name: "Default Workspace",
            colorHex: "#38BDF8",
            defaultCwd: ShellDiscoveryService.currentUserInfo().homeDirectory,
            defaultProfileId: pid,
            tabs: [tab],
            activeTabId: tab.tabId
        )
    }

    private func createTabConfig(profileId: String, cwd: String? = nil) -> TerminalPaneConfig {
        let profile = profiles.first { $0.id == profileId }
        let pTheme = (profile?.themeId != nil && profile?.themeId != "default") ? profile?.themeId : nil
        return TerminalPaneConfig(
            profileId: profileId,
            title: profile?.name ?? "Terminal",
            cwd: cwd,
            themeId: pTheme
        )
    }

    private func ensureSessionsStarted(for layout: LayoutNode) {
        for paneId in layout.allPaneIds {
            if sessions[paneId] == nil, let config = layout.findPane(paneId) {
                startSession(for: config)
            }
        }
    }

    private func startSession(for config: TerminalPaneConfig, recoveryMode: RecoveryMode? = nil) {
        let profile = profiles.first { $0.id == config.profileId }
            ?? profiles.first(where: { $0.available })
            ?? ShellProfile(
                id: "fallback.zsh",
                name: "Zsh",
                shell: .zsh,
                executablePath: "/bin/zsh",
                args: ["-l"]
            )

        let req = LaunchRequest(
            profile: profile,
            overrideCwd: config.cwd,
            recoveryMode: recoveryMode,
            shellIntegrationEnabled: settings.shellIntegrationEnabled,
            paneId: config.paneId,
            separateTerminalHistory: settings.separateTerminalHistory,
            cols: 100,
            rows: 30
        )

        do {
            let plan = try LaunchPlannerService.buildPlan(request: req)
            let session = LiveTerminalSession(
                id: config.paneId,
                profile: profile,
                plan: plan,
                scrollbackLines: settings.scrollbackLines
            )
            session.allProfilesProvider = { [weak self] in
                self?.profiles ?? []
            }
            session.onSessionUpdate = { [weak self, weak session] in
                guard let self, let session else { return }
                self.syncSessionMetadata(paneId: config.paneId, session: session)
            }
            session.onOutputReceived = { [weak self, weak session] in
                guard let self, let session else { return }
                let nowUptime = ProcessInfo.processInfo.systemUptime
                let lastMark = self.lastOutputActivityMarkByPane[config.paneId] ?? 0
                if nowUptime - lastMark >= 5.0 {
                    self.lastOutputActivityMarkByPane[config.paneId] = nowUptime
                    self.markTabActive(containingPaneId: config.paneId)
                }
                let isInActiveTab = self.activeTab?.layout.allPaneIds.contains(config.paneId) ?? false
                if !isInActiveTab && !session.unreadActivity {
                    session.unreadActivity = true
                }
            }
            session.onFailureReport = { [weak self] report in
                self?.recordFailureReport(report)
            }
            sessions[config.paneId] = session
            session.start { [weak self] event in
                self?.diagnosticEvents.append(event)
            }
        } catch {
            let report = LaunchFailureReport(
                sessionId: config.paneId,
                profileId: profile.id,
                profileName: profile.name,
                shell: profile.shell,
                executable: profile.executablePath,
                arguments: profile.args,
                cwd: config.cwd ?? ShellDiscoveryService.currentUserInfo().homeDirectory,
                envMode: profile.envMode,
                stage: .executableResolution,
                stageSummary: error.localizedDescription,
                suggestedRecoveries: LaunchPlannerService.recoverySuggestions(
                    for: profile.shell,
                    currentMode: profile.envMode,
                    failedProfileId: profile.id,
                    allProfiles: profiles
                )
            )
            recordFailureReport(report)
            let failedSession = LiveTerminalSession(
                id: config.paneId,
                profile: profile,
                plan: LaunchPlan(
                    executable: profile.executablePath,
                    arguments: profile.args,
                    cwd: ShellDiscoveryService.currentUserInfo().homeDirectory,
                    envMode: profile.envMode,
                    environment: [:],
                    cols: 80,
                    rows: 24,
                    warnings: [],
                    envDiagnostics: EnvironmentService.inspect(mode: profile.envMode)
                )
            )
            failedSession.state = .failed
            failedSession.failureReport = report
            sessions[config.paneId] = failedSession
            recordDiagnostic(
                category: "LaunchPlan",
                level: .error,
                sessionId: config.paneId,
                stage: .executableResolution,
                message: error.localizedDescription
            )
        }
    }

    private func recordFailureReport(_ report: LaunchFailureReport) {
        recentFailureReports.insert(report, at: 0)
        if recentFailureReports.count > 20 {
            recentFailureReports.removeLast(recentFailureReports.count - 20)
        }
    }

    public static func folderDisplayName(for path: String?) -> String? {
        guard let raw = path?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if raw == "/" { return "/" }
        let clean = raw.hasSuffix("/") && raw.count > 1 ? String(raw.dropLast()) : raw
        let name = URL(fileURLWithPath: clean).lastPathComponent
        return name.isEmpty ? clean : name
    }

    private func syncSessionMetadata(paneId: String, session: LiveTerminalSession) {
        for wsIdx in workspaces.indices {
            for tabIdx in workspaces[wsIdx].tabs.indices {
                let tab = workspaces[wsIdx].tabs[tabIdx]
                guard let existingPane = tab.layout.findPane(paneId) else { continue }

                let nextCwd = session.cwd.path
                let cwdChanged = existingPane.cwd != nextCwd

                var nextTitle = tab.title
                if !tab.customTitle {
                    let firstPaneId = tab.layout.allPaneIds.first
                    if firstPaneId == paneId,
                       let folder = Self.folderDisplayName(for: nextCwd) {
                        nextTitle = folder
                    }
                }
                let titleChanged = nextTitle != tab.title

                if cwdChanged {
                    workspaces[wsIdx].tabs[tabIdx].layout = tab.layout.updatingPane(paneId) { pane in
                        pane.cwd = nextCwd
                    }
                }
                if titleChanged {
                    workspaces[wsIdx].tabs[tabIdx].title = nextTitle
                }
                return
            }
        }
    }

    private func refreshAllLiveCwds() {
        let activePaneIds = Set(activeTab?.layout.allPaneIds ?? [])
        for (paneId, session) in sessions where session.state == .running {
            session.refreshLiveCwd()
            // Only periodically refresh git status for visible active-tab panes;
            // background tabs refresh on CWD change, command completion, or tab activation.
            if isAppVisible && activePaneIds.contains(paneId) {
                session.refreshGitStatus()
            }
        }
    }

    private func refreshAllForegroundProcesses() {
        processPollTick &+= 1

        // When window is occluded/minimized, drastically reduce polling (every ~10.5s)
        // just to keep idle-tab auto-sleep state accurate.
        if !isAppVisible {
            guard processPollTick % 7 == 0 else { return }
            for session in sessions.values where session.state == .running {
                session.refreshForegroundProcess(includeActivityClassification: settings.showTabActivityIndicators)
            }
            return
        }

        let activePaneIds = Set(activeTab?.layout.allPaneIds ?? [])
        let pollBackgroundTabs = (processPollTick % 4 == 0) // ~6s for background tabs
        let classify = settings.showTabActivityIndicators

        for (paneId, session) in sessions where session.state == .running {
            if activePaneIds.contains(paneId) || pollBackgroundTabs || session.isSubprocessLensExpanded {
                session.refreshForegroundProcess(includeActivityClassification: classify)
            }
        }
    }

    // MARK: - Tab Sleep / Hibernate

    public func isTabSleeping(_ tab: WorkspaceTab) -> Bool {
        let paneIds = tab.layout.allPaneIds
        return !paneIds.isEmpty && paneIds.allSatisfy { sessions[$0] == nil }
    }

    public func isPaneSleeping(_ paneId: String) -> Bool {
        guard sessions[paneId] == nil else { return false }
        return workspaces.contains { ws in
            ws.tabs.contains { $0.layout.allPaneIds.contains(paneId) }
        }
    }

    private func markTabActive(tabId: String, at date: Date = Date()) {
        tabLastActiveAt[tabId] = date
    }

    private func markTabActive(containingPaneId paneId: String, at date: Date = Date()) {
        for ws in workspaces {
            if let tab = ws.tabs.first(where: { $0.layout.allPaneIds.contains(paneId) }) {
                tabLastActiveAt[tab.tabId] = date
                return
            }
        }
    }

    public func isTabIdleAndSafeToSleep(_ tab: WorkspaceTab) -> Bool {
        let paneIds = tab.layout.allPaneIds
        guard !paneIds.isEmpty else { return false }
        let liveSessions = paneIds.compactMap { sessions[$0] }
        guard !liveSessions.isEmpty else { return false }

        for session in liveSessions {
            if session.state == .starting || session.state == .failed {
                return false
            }
            if session.commandRunning
                || !session.subprocesses.isEmpty
                || !session.listeningPorts.isEmpty
                || session.serverListeningHint
                || session.activityKind != .idle {
                return false
            }
            if let progress = session.progress, progress.kind != .hidden {
                return false
            }
        }
        return true
    }

    public func canAutoSleepTab(_ tab: WorkspaceTab, workspaceId: String, now: Date = Date()) -> Bool {
        let timeoutMinutes = settings.tabSleepTimeoutMinutes
        guard timeoutMinutes > 0 else { return false }
        if workspaceId == activeWorkspaceId && tab.tabId == activeTab?.tabId {
            return false
        }
        guard isTabIdleAndSafeToSleep(tab) else { return false }
        let lastActive = tabLastActiveAt[tab.tabId] ?? now
        return now.timeIntervalSince(lastActive) >= TimeInterval(timeoutMinutes * 60)
    }

    public func sleepTab(_ tabId: String, inWorkspaceId workspaceId: String? = nil) {
        let targetWsId = workspaceId ?? activeWorkspaceId
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == targetWsId }),
              let tabIdx = workspaces[wsIdx].tabs.firstIndex(where: { $0.tabId == tabId }) else {
            return
        }
        let tab = workspaces[wsIdx].tabs[tabIdx]
        var updatedLayout = tab.layout
        var closedCount = 0

        for pid in tab.layout.allPaneIds {
            if let session = sessions.removeValue(forKey: pid) {
                if session.state == .running {
                    session.refreshLiveCwd(synchronous: true)
                }
                let latestCwd = session.cwd.path
                if !latestCwd.isEmpty {
                    updatedLayout = updatedLayout.updatingPane(pid) { pane in
                        pane.cwd = latestCwd
                    }
                }
                session.close(force: false)
                closedCount += 1
            }
        }

        workspaces[wsIdx].tabs[tabIdx].layout = updatedLayout
        if closedCount > 0 {
            persistWorkspaces()
            recordDiagnostic(
                category: "TabSleep",
                level: .info,
                message: "Put tab \"\(tab.title)\" to sleep (\(closedCount) session(s) released)"
            )
        }
    }

    public func wakeTab(_ tabId: String, inWorkspaceId workspaceId: String? = nil) {
        let targetWsId = workspaceId ?? activeWorkspaceId
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == targetWsId }),
              let tab = workspaces[wsIdx].tabs.first(where: { $0.tabId == tabId }) else {
            return
        }
        tabLastActiveAt[tabId] = Date()
        if targetWsId == activeWorkspaceId {
            workspaces[wsIdx].activeTabId = tabId
            if let first = tab.layout.allPaneIds.first,
               focusedPaneId == nil || !tab.layout.allPaneIds.contains(focusedPaneId ?? "") {
                focusedPaneId = first
            }
        }
        ensureSessionsStarted(for: tab.layout)
        persistWorkspaces()
    }

    public func wakeTab(containingPaneId paneId: String) {
        for ws in workspaces {
            if let tab = ws.tabs.first(where: { $0.layout.allPaneIds.contains(paneId) }) {
                wakeTab(tab.tabId, inWorkspaceId: ws.id)
                focusedPaneId = paneId
                return
            }
        }
    }

    public func sleepInactiveTabs() {
        var sleptCount = 0
        for ws in workspaces {
            for tab in ws.tabs {
                if ws.id == activeWorkspaceId && tab.tabId == activeTab?.tabId {
                    continue
                }
                if isTabIdleAndSafeToSleep(tab) {
                    sleepTab(tab.tabId, inWorkspaceId: ws.id)
                    sleptCount += 1
                }
            }
        }
        if sleptCount > 0 {
            recordDiagnostic(
                category: "TabSleep",
                level: .info,
                message: "Slept \(sleptCount) idle background tab(s)"
            )
        }
    }

    public func sleepIdleTabsIfNeeded(now: Date = Date()) {
        guard settings.tabSleepTimeoutMinutes > 0 else { return }
        for ws in workspaces {
            for tab in ws.tabs {
                if canAutoSleepTab(tab, workspaceId: ws.id, now: now) {
                    sleepTab(tab.tabId, inWorkspaceId: ws.id)
                }
            }
        }
    }

    private func recordDiagnostic(
        category: String,
        level: EventLevel,
        sessionId: String? = nil,
        stage: LaunchStage? = nil,
        message: String
    ) {
        diagnosticEvents.append(
            DiagnosticEvent(
                category: category,
                level: level,
                sessionId: sessionId,
                stage: stage,
                message: message
            )
        )
        if diagnosticEvents.count > 500 {
            diagnosticEvents.removeFirst(diagnosticEvents.count - 500)
        }
    }
}
