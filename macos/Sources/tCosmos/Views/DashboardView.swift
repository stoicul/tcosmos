import AppKit
import SwiftUI

public struct VisualEffectBackground: NSViewRepresentable {
    public let material: NSVisualEffectView.Material
    public let blendingMode: NSVisualEffectView.BlendingMode

    public init(
        material: NSVisualEffectView.Material = .underWindowBackground,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    ) {
        self.material = material
        self.blendingMode = blendingMode
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

public struct DashboardView: View {
    @ObservedObject public var appState: AppState

    public init(appState: AppState) {
        self.appState = appState
    }

    private var activeTheme: TerminalThemePreset {
        TerminalThemePreset.preset(for: appState.settings.themeId)
    }

    public var body: some View {
        ZStack {
            if appState.settings.translucentWindow {
                VisualEffectBackground(material: .underWindowBackground, blendingMode: .behindWindow)
                    .ignoresSafeArea()
            } else {
                activeTheme.background.swiftUIColor.ignoresSafeArea()
            }

            HStack(spacing: 0) {
                if appState.settings.showSidebar && !appState.focusMode {
                    SidebarView(appState: appState)
                        .frame(width: 248)
                    Divider()
                }

                VStack(spacing: 0) {
                    if !appState.focusMode {
                        TabBarView(appState: appState)
                        Divider()
                    }

                    if appState.settings.showShellSyntaxHints && !appState.bannerDismissed && !appState.focusMode,
                       let session = appState.focusedSession {
                        HStack(spacing: 8) {
                            Image(systemName: "terminal.fill")
                                .font(.caption)
                                .foregroundColor(CosmosBrandTheme.skyAccent)
                            Text("Real Shell Mode (\(session.profile.name)):")
                                .font(.caption.bold())
                            Text(session.profile.shell.syntaxHint)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Button {
                                appState.bannerDismissed = true
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.05))
                        Divider()
                    }

                    if appState.showSearchBar {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(.secondary)
                            TextField("Search terminal output...", text: $appState.searchQuery)
                                .textFieldStyle(.roundedBorder)
                            Button("Done") {
                                appState.showSearchBar = false
                                appState.searchQuery = ""
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.05))
                        Divider()
                    }

                    if let tab = appState.activeTab {
                        SplitTreeView(
                            node: tab.layout,
                            appState: appState,
                            theme: activeTheme
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        VStack(spacing: 12) {
                            Text("No active terminal tab")
                                .foregroundColor(.secondary)
                            Button("Open Terminal") {
                                appState.openNewTab()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }

                    if !appState.focusMode {
                        Divider()
                        StatusBarView(appState: appState)
                    }
                }
            }

            if appState.focusMode {
                VStack {
                    HStack {
                        Spacer()
                        Button {
                            appState.focusMode = false
                        } label: {
                            Label("Exit Focus", systemImage: "arrow.down.right.and.arrow.up.left")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .padding(10)
                    }
                    Spacer()
                }
            }
        }
        .sheet(item: $appState.activeSheet) { sheet in
            switch sheet {
            case .doctor:
                DoctorSheetView(appState: appState)
            case .environmentInspector:
                EnvironmentInspectorSheetView(appState: appState)
            case .settings:
                SettingsSheetView(appState: appState)
            case .commandPalette:
                CommandPaletteSheetView(appState: appState)
            case .profileEditor(let profile):
                ProfileEditorSheetView(appState: appState, existingProfile: profile)
            }
        }
    }
}

public struct SidebarView: View {
    @ObservedObject public var appState: AppState
    @State private var showingNewWorkspace = false
    @State private var newWorkspaceName = ""

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                AppLogoView(size: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text("tCosmos")
                        .font(.system(size: 14, weight: .bold))
                    Text("macOS Terminal Manager")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button {
                    appState.activeSheet = .commandPalette
                } label: {
                    Image(systemName: "command")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .help("Command Palette (Cmd+Shift+P)")
            }
            .padding(.horizontal, 12)
            .padding(.top, 14)
            .padding(.bottom, 10)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Workspaces
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("WORKSPACES")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(.secondary)
                            Spacer()
                            Button {
                                showingNewWorkspace.toggle()
                            } label: {
                                Image(systemName: "plus")
                                    .font(.caption2)
                            }
                            .buttonStyle(.plain)
                        }

                        if showingNewWorkspace {
                            HStack(spacing: 4) {
                                TextField("Workspace name", text: $newWorkspaceName)
                                    .textFieldStyle(.roundedBorder)
                                    .onSubmit {
                                        appState.createWorkspace(name: newWorkspaceName)
                                        newWorkspaceName = ""
                                        showingNewWorkspace = false
                                    }
                                Button("Add") {
                                    appState.createWorkspace(name: newWorkspaceName)
                                    newWorkspaceName = ""
                                    showingNewWorkspace = false
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                        }

                        ForEach(appState.workspaces) { ws in
                            Button {
                                appState.selectWorkspace(ws.id)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "square.stack.3d.up")
                                        .font(.caption)
                                        .foregroundColor(ws.id == appState.activeWorkspaceId ? CosmosBrandTheme.skyAccent : .secondary)
                                    Text(ws.name)
                                        .font(.system(size: 12, weight: ws.id == appState.activeWorkspaceId ? .semibold : .regular))
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(ws.tabs.count)")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(ws.id == appState.activeWorkspaceId ? CosmosBrandTheme.royalBlue.opacity(0.20) : Color.clear)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // Shell Profiles
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("SHELL PROFILES")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(.secondary)
                            Spacer()
                            Button {
                                appState.activeSheet = .profileEditor(nil)
                            } label: {
                                Image(systemName: "plus")
                                    .font(.caption2)
                            }
                            .buttonStyle(.plain)
                            .help("New Custom Profile")
                        }

                        ForEach(appState.profiles) { profile in
                            HStack(spacing: 6) {
                                Button {
                                    appState.openNewTab(profileId: profile.id)
                                } label: {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(profile.available ? CosmosBrandTheme.stateRunning : CosmosBrandTheme.stateError)
                                            .frame(width: 7, height: 7)
                                        Text(profile.name)
                                            .font(.system(size: 12))
                                            .lineLimit(1)
                                        Spacer()
                                        Text(profile.shell.badge)
                                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(Color.primary.opacity(0.08))
                                            .cornerRadius(4)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                }
                                .buttonStyle(.plain)
                                .disabled(!profile.available)
                                .contextMenu {
                                    Button("Launch in New Tab") {
                                        appState.openNewTab(profileId: profile.id)
                                    }
                                    Button("Set as Default Profile") {
                                        appState.setDefaultProfile(profile.id)
                                    }
                                    if !profile.isBuiltin {
                                        Button("Edit Profile") {
                                            appState.activeSheet = .profileEditor(profile)
                                        }
                                        Button("Delete Profile", role: .destructive) {
                                            appState.deleteCustomProfile(profile.id)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Diagnostics & Tools
                    VStack(alignment: .leading, spacing: 6) {
                        Text("DIAGNOSTICS & TOOLS")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.secondary)

                        SidebarToolButton(title: "System Doctor", icon: "stethoscope") {
                            appState.activeSheet = .doctor
                        }
                        SidebarToolButton(title: "Environment Inspector", icon: "list.bullet.rectangle") {
                            appState.activeSheet = .environmentInspector
                        }
                        SidebarToolButton(title: "Settings & Appearance", icon: "gearshape") {
                            appState.activeSheet = .settings
                        }
                    }
                }
                .padding(12)
            }
        }
        .background(Color.black.opacity(appState.settings.translucentWindow ? 0.22 : 0.40))
    }
}

private struct SidebarToolButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.caption)
                    .frame(width: 16)
                    .foregroundColor(CosmosBrandTheme.skyAccent)
                Text(title)
                    .font(.system(size: 12))
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.primary.opacity(0.04))
            .cornerRadius(6)
        }
        .buttonStyle(.plain)
    }
}

public struct TabBarView: View {
    @ObservedObject public var appState: AppState
    @State private var renamingTabId: String?
    @State private var renameDraft: String = ""

    public var body: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    if let ws = appState.activeWorkspace {
                        ForEach(ws.tabs) { tab in
                            let isActive = tab.tabId == appState.activeTab?.tabId
                            HStack(spacing: 6) {
                                if tab.pinned {
                                    Image(systemName: "pin.fill")
                                        .font(.system(size: 9))
                                        .foregroundColor(CosmosBrandTheme.skyAccent)
                                }
                                if renamingTabId == tab.tabId {
                                    TextField("Tab Title", text: $renameDraft)
                                        .textFieldStyle(.plain)
                                        .frame(width: 110)
                                        .onSubmit {
                                            appState.renameTab(tab.tabId, newTitle: renameDraft)
                                            renamingTabId = nil
                                        }
                                } else {
                                    Text(tab.title)
                                        .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                                        .lineLimit(1)
                                }
                                if !tab.pinned {
                                    Button {
                                        appState.closeTab(tab.tabId)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundColor(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(isActive ? CosmosBrandTheme.royalBlue.opacity(0.28) : Color.primary.opacity(0.05))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(isActive ? CosmosBrandTheme.skyAccent.opacity(0.5) : Color.clear, lineWidth: 1)
                            )
                            .onTapGesture {
                                appState.selectTab(tab.tabId)
                            }
                            .contextMenu {
                                Button("Rename Tab") {
                                    renameDraft = tab.title
                                    renamingTabId = tab.tabId
                                }
                                Button(tab.pinned ? "Unpin Tab" : "Pin Tab") {
                                    appState.togglePinTab(tab.tabId)
                                }
                                Button("Duplicate Tab") {
                                    appState.duplicateActiveTab()
                                }
                                Divider()
                                Button("Close Tab", role: .destructive) {
                                    appState.closeTab(tab.tabId)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
            }

            Spacer()

            HStack(spacing: 4) {
                Button {
                    appState.openNewTab()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("New Tab (Cmd+T)")

                Menu {
                    ForEach(appState.profiles.filter(\.available)) { profile in
                        Button(profile.name) {
                            appState.openNewTab(profileId: profile.id)
                        }
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.caption2)
                }
                .menuStyle(.borderlessButton)
                .frame(width: 22)

                Button {
                    appState.splitFocusedPane(direction: .horizontal)
                } label: {
                    Image(systemName: "rectangle.split.2x1")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Split Right (Cmd+D)")

                Button {
                    appState.splitFocusedPane(direction: .vertical)
                } label: {
                    Image(systemName: "rectangle.split.1x2")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Split Down (Cmd+Shift+D)")

                Button {
                    appState.showSearchBar.toggle()
                } label: {
                    Image(systemName: "magnifyingglass")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Find in Terminal (Cmd+F)")

                Button {
                    appState.focusMode.toggle()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Focus Mode")
            }
            .padding(.trailing, 8)
        }
        .frame(height: 36)
        .background(Color.black.opacity(appState.settings.translucentWindow ? 0.16 : 0.30))
    }
}

public struct StatusBarView: View {
    @ObservedObject public var appState: AppState

    public var body: some View {
        HStack(spacing: 12) {
            if let session = appState.focusedSession {
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor(for: session.state))
                        .frame(width: 7, height: 7)
                    Text(session.profile.shell.badge)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                    Text(session.state.rawValue.uppercased())
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.secondary)
                }

                if session.pid > 0 {
                    Text("PID \(session.pid)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                }

                Text(session.cwd.path)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer()

                Text("Env: \(session.plan.envMode.label)")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)

                Text("\(session.buffer.cols)×\(session.buffer.rows)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
            } else {
                Text("Ready")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(Color.black.opacity(appState.settings.translucentWindow ? 0.18 : 0.35))
    }

    private func statusColor(for state: SessionState) -> Color {
        switch state {
        case .running: return CosmosBrandTheme.stateRunning
        case .starting, .validating, .created: return CosmosBrandTheme.stateWarning
        case .failed: return CosmosBrandTheme.stateError
        case .closing, .exited: return CosmosBrandTheme.stateInfo
        }
    }
}
