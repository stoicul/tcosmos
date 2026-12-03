import Darwin
import Foundation
import SwiftUI

public enum ActiveSheet: Identifiable, Equatable {
    case doctor
    case environmentInspector
    case settings
    case commandPalette
    case profileEditor(ShellProfile?)

    public var id: String {
        switch self {
        case .doctor: return "doctor"
        case .environmentInspector: return "environmentInspector"
        case .settings: return "settings"
        case .commandPalette: return "commandPalette"
        case .profileEditor(let p): return "profileEditor-\(p?.id ?? "new")"
        }
    }
}

@MainActor
public final class AppState: ObservableObject {
    @Published public var profiles: [ShellProfile] = []
    @Published public var defaultProfileId: String?
    @Published public var workspaces: [Workspace] = []
    @Published public var activeWorkspaceId: String?
    @Published public var focusedPaneId: String?
    @Published public var sessions: [String: LiveTerminalSession] = [:]
    @Published public var settings: AppSettings
    @Published public var diagnosticEvents: [DiagnosticEvent] = []
    @Published public var activeSheet: ActiveSheet?
    @Published public var focusMode: Bool = false
    @Published public var bannerDismissed: Bool = false
    @Published public var searchQuery: String = ""
    @Published public var showSearchBar: Bool = false

    public let storage = StorageService()
    private var profilesDoc: ProfilesDocument
    private var cwdTimer: Timer?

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

        if let tab = activeTab {
            focusedPaneId = tab.layout.allPaneIds.first
            ensureSessionsStarted(for: tab.layout)
        }

        cwdTimer?.invalidate()
        cwdTimer = Timer.scheduledTimer(withTimeInterval: 10.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAllLiveCwds()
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

    public func refreshProfiles() {
        profilesDoc = storage.loadProfiles()
        profiles = ShellDiscoveryService.resolveAllProfiles(doc: profilesDoc)
        defaultProfileId = ShellDiscoveryService.chooseDefaultProfile(
            from: profiles,
            configuredDefaultId: profilesDoc.defaultProfileId
        )?.id
    }

    public func openNewTab(profileId: String? = nil, cwd: String? = nil) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }) else { return }
        let targetProfileId = profileId ?? workspaces[wsIdx].defaultProfileId ?? defaultProfileId ?? profiles.first?.id ?? "local.zsh"
        let profile = profiles.first { $0.id == targetProfileId }
        let paneConfig = TerminalPaneConfig(
            profileId: targetProfileId,
            title: profile?.name,
            cwd: cwd ?? workspaces[wsIdx].defaultCwd
        )
        let tab = WorkspaceTab(
            title: profile?.name ?? "Terminal",
            layout: .terminal(paneConfig)
        )
        workspaces[wsIdx].tabs.append(tab)
        workspaces[wsIdx].activeTabId = tab.tabId
        workspaces[wsIdx].updatedAt = Date()
        focusedPaneId = paneConfig.paneId
        persistWorkspaces()
        startSession(for: paneConfig)
    }

    public func selectTab(_ tabId: String) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }) else { return }
        workspaces[wsIdx].activeTabId = tabId
        if let tab = workspaces[wsIdx].tabs.first(where: { $0.tabId == tabId }) {
            focusedPaneId = tab.layout.allPaneIds.first
            ensureSessionsStarted(for: tab.layout)
        }
        persistWorkspaces()
    }

    public func duplicateActiveTab() {
        guard let tab = activeTab else { return }
        let firstPaneId = tab.layout.allPaneIds.first
        let firstPane = firstPaneId.flatMap { tab.layout.findPane($0) }
        let liveCwd = firstPaneId.flatMap { sessions[$0]?.cwd.path } ?? firstPane?.cwd
        openNewTab(profileId: firstPane?.profileId, cwd: liveCwd)
    }

    public func splitFocusedPane(direction: SplitDirection) {
        guard let paneId = focusedPaneId,
              let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }),
              let tabIdx = workspaces[wsIdx].tabs.firstIndex(where: { $0.tabId == activeTab?.tabId }) else {
            return
        }
        let existingConfig = workspaces[wsIdx].tabs[tabIdx].layout.findPane(paneId)
        let profileId = existingConfig?.profileId ?? defaultProfileId ?? "local.zsh"
        let inheritedCwd = sessions[paneId]?.cwd.path ?? existingConfig?.cwd
        let newPane = TerminalPaneConfig(
            profileId: profileId,
            title: profiles.first(where: { $0.id == profileId })?.name,
            cwd: inheritedCwd
        )
        workspaces[wsIdx].tabs[tabIdx].layout = workspaces[wsIdx].tabs[tabIdx].layout.splitting(
            paneId: paneId,
            direction: direction,
            newPane: newPane
        )
        focusedPaneId = newPane.paneId
        persistWorkspaces()
        startSession(for: newPane)
    }

    public func closePane(_ paneId: String) {
        if let session = sessions[paneId] {
            session.close(force: false)
            sessions.removeValue(forKey: paneId)
        }
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }),
              let tabIdx = workspaces[wsIdx].tabs.firstIndex(where: { $0.layout.allPaneIds.contains(paneId) }) else {
            return
        }
        if let remaining = workspaces[wsIdx].tabs[tabIdx].layout.removing(paneId: paneId) {
            workspaces[wsIdx].tabs[tabIdx].layout = remaining
            if focusedPaneId == paneId {
                focusedPaneId = remaining.allPaneIds.first
            }
        } else {
            workspaces[wsIdx].tabs.remove(at: tabIdx)
            if workspaces[wsIdx].tabs.isEmpty {
                let fallback = createTabConfig(profileId: defaultProfileId ?? "local.zsh")
                let tab = WorkspaceTab(title: fallback.title ?? "Terminal", layout: .terminal(fallback))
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

    public func closeTab(_ tabId: String) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }),
              let tab = workspaces[wsIdx].tabs.first(where: { $0.tabId == tabId }) else {
            return
        }
        for pid in tab.layout.allPaneIds {
            if let session = sessions.removeValue(forKey: pid) {
                session.close(force: false)
            }
        }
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
            focusedPaneId = tab.layout.allPaneIds.first
            ensureSessionsStarted(for: tab.layout)
        }
        persistWorkspaces()
    }

    public func createWorkspace(name: String, defaultCwd: String? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let pane = createTabConfig(profileId: defaultProfileId ?? "local.zsh", cwd: defaultCwd)
        let tab = WorkspaceTab(title: pane.title ?? "Terminal", layout: .terminal(pane))
        let ws = Workspace(
            name: trimmed,
            defaultCwd: defaultCwd,
            defaultProfileId: defaultProfileId,
            tabs: [tab],
            activeTabId: tab.tabId
        )
        workspaces.append(ws)
        activeWorkspaceId = ws.id
        focusedPaneId = pane.paneId
        persistWorkspaces()
        startSession(for: pane)
    }

    public func recoverPane(_ paneId: String, mode: RecoveryMode) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }),
              let tab = workspaces[wsIdx].tabs.first(where: { $0.layout.allPaneIds.contains(paneId) }),
              let config = tab.layout.findPane(paneId) else {
            return
        }
        sessions[paneId]?.close(force: true)
        sessions.removeValue(forKey: paneId)
        startSession(for: config, recoveryMode: mode)
    }

    public func saveCustomProfile(_ profile: ShellProfile) {
        var doc = storage.loadProfiles()
        if let idx = doc.customProfiles.firstIndex(where: { $0.id == profile.id }) {
            doc.customProfiles[idx] = profile
        } else {
            doc.customProfiles.append(profile)
        }
        storage.saveProfiles(doc)
        refreshProfiles()
    }

    public func deleteCustomProfile(_ profileId: String) {
        var doc = storage.loadProfiles()
        doc.customProfiles.removeAll { $0.id == profileId }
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
    }

    public func toggleSidebar() {
        settings.showSidebar.toggle()
        storage.saveSettings(settings)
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
            appVersion: "0.1.0",
            generatedAt: Date(),
            osVersion: "macOS \(osVer)",
            architecture: arch,
            ptySupported: true,
            procCwdSupported: true,
            profiles: statuses,
            recentEvents: Array(diagnosticEvents.suffix(30).reversed()),
            notes: [
                "Doctor checks are strictly read-only and never modify ~/.zshrc, ~/.bash_profile, or system paths.",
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
        for session in sessions.values {
            session.close(force: false)
        }
        persistWorkspaces()
    }

    private func createDefaultWorkspace() -> Workspace {
        let pid = defaultProfileId ?? profiles.first?.id ?? "local.zsh"
        let pane = createTabConfig(profileId: pid)
        let tab = WorkspaceTab(title: pane.title ?? "Zsh", layout: .terminal(pane))
        return Workspace(
            name: "Default Workspace",
            defaultCwd: ShellDiscoveryService.currentUserInfo().homeDirectory,
            defaultProfileId: pid,
            tabs: [tab],
            activeTabId: tab.tabId
        )
    }

    private func createTabConfig(profileId: String, cwd: String? = nil) -> TerminalPaneConfig {
        let profile = profiles.first { $0.id == profileId }
        return TerminalPaneConfig(
            profileId: profileId,
            title: profile?.name ?? "Terminal",
            cwd: cwd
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
            session.onSessionUpdate = { [weak self, weak session] in
                guard let self, let session else { return }
                self.syncSessionMetadata(paneId: config.paneId, session: session)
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
                    currentMode: profile.envMode
                )
            )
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

    private func syncSessionMetadata(paneId: String, session: LiveTerminalSession) {
        guard let wsIdx = workspaces.firstIndex(where: { $0.id == activeWorkspaceId }) else { return }
        for tabIdx in workspaces[wsIdx].tabs.indices {
            if workspaces[wsIdx].tabs[tabIdx].layout.allPaneIds.contains(paneId) {
                workspaces[wsIdx].tabs[tabIdx].layout = workspaces[wsIdx].tabs[tabIdx].layout.updatingPane(paneId) { pane in
                    pane.cwd = session.cwd.path
                }
                if !workspaces[wsIdx].tabs[tabIdx].customTitle && !session.title.isEmpty {
                    workspaces[wsIdx].tabs[tabIdx].title = session.title
                }
                break
            }
        }
    }

    private func refreshAllLiveCwds() {
        for session in sessions.values where session.state == .running {
            session.refreshLiveCwd()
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
        if diagnosticEvents.count > 400 {
            diagnosticEvents.removeFirst(diagnosticEvents.count - 400)
        }
    }
}
