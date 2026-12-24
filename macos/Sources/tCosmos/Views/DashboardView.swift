import AppKit
import SwiftUI
import UniformTypeIdentifiers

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
        view.state = .followsWindowActiveState
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material {
            nsView.material = material
        }
        if nsView.blendingMode != blendingMode {
            nsView.blendingMode = blendingMode
        }
        if nsView.state != .followsWindowActiveState {
            nsView.state = .followsWindowActiveState
        }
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
            // Window backdrop layer
            if let material = appState.settings.backdropEffect.nsMaterial {
                VisualEffectBackground(material: material, blendingMode: .behindWindow)
                    .ignoresSafeArea()
            } else if appState.settings.terminalOpacity < 0.99 {
                CosmosUI.bgRoot.opacity(0.05)
                    .ignoresSafeArea()
            } else {
                CosmosUI.bgRoot
                    .ignoresSafeArea()
            }

            VStack(spacing: 0) {
                if !appState.focusMode {
                    TabBarView(appState: appState)
                    Rectangle()
                        .fill(CosmosUI.border)
                        .frame(height: 1)
                }

                HStack(spacing: 0) {
                    if !appState.focusMode {
                        if appState.settings.showSidebar {
                            SidebarView(appState: appState)
                                .frame(width: 252)
                            Rectangle()
                                .fill(CosmosUI.border)
                                .frame(width: 1)
                        } else {
                            CollapsedSidebarRail(appState: appState)
                                .frame(width: 48)
                            Rectangle()
                                .fill(CosmosUI.border)
                                .frame(width: 1)
                        }
                    }

                    VStack(spacing: 0) {
                        if appState.settings.showShellSyntaxHints && !appState.bannerDismissed && !appState.focusMode,
                           let session = appState.focusedSession {
                            HStack(spacing: 8) {
                                Image(systemName: "terminal.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(CosmosUI.accent)
                                Text("Real Shell Mode (\(session.profile.name)):")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(CosmosUI.textPrimary)
                                Text(session.profile.shell.syntaxHint)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(CosmosUI.textSecondary)
                                    .lineLimit(1)
                                Spacer()
                                CosmosIconButton(systemImage: "xmark", help: "Dismiss hint", size: 10, boxSize: 20) {
                                    appState.bannerDismissed = true
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(CosmosUI.accent.opacity(0.08))
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(CosmosUI.accent.opacity(0.22)).frame(height: 1)
                            }
                        }

                        if appState.showSearchBar {
                            GlobalSearchBar(appState: appState)
                        }

                        if appState.activeBroadcastPaneIds.count > 1 && !appState.focusMode {
                            HStack(spacing: 8) {
                                Image(systemName: "dot.radiowaves.left.and.right")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(CosmosUI.warning)
                                Text("Broadcast Input Active:")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(CosmosUI.warning)
                                Text("Typing is mirrored across \(appState.activeBroadcastPaneIds.count) synced panes.")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(CosmosUI.textSecondary)
                                Spacer()
                                Button("Stop Broadcast (⌘⇧B)") {
                                    appState.toggleTabBroadcast()
                                }
                                .buttonStyle(CosmosSecondaryButtonStyle())
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(CosmosUI.warning.opacity(0.11))
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(CosmosUI.warning.opacity(0.35)).frame(height: 1)
                            }
                        }

                        ZStack(alignment: .topTrailing) {
                            if let tab = appState.activeTab {
                                if let zoomedId = appState.activeZoomedPaneId,
                                   let zoomedConfig = tab.layout.findPane(zoomedId) {
                                    TerminalPaneView(
                                        config: zoomedConfig,
                                        appState: appState,
                                        theme: TerminalThemePreset.preset(for: zoomedConfig.themeId ?? activeTheme.id)
                                    )
                                    .id(zoomedConfig.paneId)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .overlay(alignment: .bottomTrailing) {
                                        Button {
                                            appState.togglePaneZoom(zoomedConfig.paneId)
                                        } label: {
                                            HStack(spacing: 5) {
                                                Image(systemName: "arrow.down.right.and.arrow.up.left")
                                                    .font(.system(size: 10, weight: .semibold))
                                                Text("Zoomed (1 of \(tab.layout.allPaneIds.count)) · ⌘⇧↩")
                                                    .font(.system(size: 10.5, weight: .semibold))
                                            }
                                            .foregroundColor(CosmosUI.textPrimary)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(
                                                Capsule()
                                                    .fill(CosmosUI.bgElevated.opacity(0.92))
                                            )
                                            .overlay(
                                                Capsule()
                                                    .stroke(CosmosUI.accent.opacity(0.55), lineWidth: 1)
                                            )
                                            .shadow(color: Color.black.opacity(0.35), radius: 8, y: 2)
                                        }
                                        .buttonStyle(.plain)
                                        .padding(12)
                                        .cosmosTooltip("Restore all \(tab.layout.allPaneIds.count) split panes (Cmd+Shift+Return)")
                                    }
                                } else {
                                    SplitTreeView(
                                        node: tab.layout,
                                        appState: appState,
                                        theme: activeTheme
                                    )
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                }
                            } else {
                                VStack(spacing: 14) {
                                    AppLogoView(size: 44)
                                    Text("No active terminal tab")
                                        .font(.system(size: 13))
                                        .foregroundColor(CosmosUI.textSecondary)
                                    Button("Open Default Shell") {
                                        appState.openNewTab()
                                    }
                                    .buttonStyle(CosmosPrimaryButtonStyle())
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(CosmosUI.bgRoot.opacity(appState.settings.isTerminalTranslucent ? 0.45 : 1.0))
                            }

                            if appState.focusMode {
                                Button {
                                    appState.focusMode = false
                                } label: {
                                    Label("Exit Focus", systemImage: "arrow.down.right.and.arrow.up.left")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .buttonStyle(CosmosSecondaryButtonStyle())
                                .opacity(0.85)
                                .padding(10)
                            }
                        }
                    }
                }

                if !appState.focusMode {
                    Rectangle()
                        .fill(CosmosUI.border)
                        .frame(height: 1)
                    StatusBarView(appState: appState)
                }
            }

            if let paste = appState.pendingMultilinePaste {
                MultilinePasteModal(
                    paste: paste,
                    onCancel: { appState.pendingMultilinePaste = nil },
                    onConfirm: { appState.confirmPendingMultilinePaste() }
                )
            }
        }
        .preferredColorScheme(.dark)
        .sheet(item: $appState.activeSheet) { sheet in
            switch sheet {
            case .doctor:
                DoctorSheetView(appState: appState)
            case .environmentInspector(let initialMode, let initialTab):
                EnvironmentInspectorSheetView(
                    appState: appState,
                    initialMode: initialMode,
                    initialTab: initialTab
                )
            case .settings:
                SettingsSheetView(appState: appState)
            case .commandPalette:
                CommandPaletteSheetView(appState: appState)
            case .expose:
                WorkspaceExposeSheetView(appState: appState)
            case .profileEditor(let profile):
                ProfileEditorSheetView(appState: appState, existingProfile: profile)
            }
        }
    }
}

private struct GlobalSearchBar: View {
    @ObservedObject var appState: AppState

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundColor(CosmosUI.textSecondary)
            TextField("Find in terminal output...", text: $appState.searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundColor(CosmosUI.textPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 5).fill(CosmosUI.bgRoot))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(CosmosUI.borderStrong, lineWidth: 1))
                .frame(maxWidth: 280)
                .onSubmit {
                    appState.objectWillChange.send()
                }
            Spacer()
            Button("Done") {
                appState.showSearchBar = false
                appState.searchQuery = ""
            }
            .buttonStyle(CosmosSecondaryButtonStyle())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(CosmosUI.bgElevated)
        .overlay(alignment: .bottom) {
            Rectangle().fill(CosmosUI.border).frame(height: 1)
        }
    }
}

public struct CollapsedSidebarRail: View {
    @ObservedObject public var appState: AppState
    @State private var colorPopoverWsId: String?
    @State private var renamePopoverWsId: String?
    @State private var renameDraft: String = ""

    public var body: some View {
        VStack(spacing: 6) {
            CosmosIconButton(systemImage: "sidebar.left", help: "Expand Left Panel (Cmd+B)", size: 13, boxSize: 28, tooltipPlacement: .trailing) {
                appState.toggleSidebar()
            }
            CosmosIconButton(systemImage: "plus", help: "New Default Shell Tab (Cmd+T)", size: 13, boxSize: 28, tooltipPlacement: .trailing) {
                appState.openNewTab()
            }
            CosmosIconButton(systemImage: "magnifyingglass", help: "Command Palette (Cmd+Shift+P)", size: 12, boxSize: 28, tooltipPlacement: .trailing) {
                appState.activeSheet = .commandPalette
            }

            Rectangle()
                .fill(CosmosUI.border)
                .frame(width: 22, height: 1)
                .padding(.vertical, 3)

            // Workspace folder switcher visible while sidebar is collapsed
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 5) {
                    ForEach(appState.workspaces) { ws in
                        let isActive = ws.id == appState.activeWorkspaceId
                        let folderColor = Color(hexString: ws.resolvedColorHex) ?? CosmosUI.accent
                        Button {
                            appState.selectWorkspace(ws.id)
                        } label: {
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(isActive ? CosmosUI.bgActive : Color.clear)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7)
                                            .stroke(isActive ? folderColor.opacity(0.65) : Color.clear, lineWidth: 1)
                                    )

                                Image(systemName: "folder.fill")
                                    .font(.system(size: 13.5))
                                    .foregroundColor(folderColor)
                                    .opacity(isActive ? 1.0 : 0.78)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                                if isActive {
                                    RoundedRectangle(cornerRadius: 1.5)
                                        .fill(folderColor)
                                        .frame(width: 2.5, height: 14)
                                        .padding(.leading, 1)
                                }
                            }
                            .frame(width: 30, height: 28)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .cosmosTooltip("\(ws.name) (\(ws.tabs.count) tab\(ws.tabs.count == 1 ? "" : "s"))", placement: .trailing)
                        .popover(
                            isPresented: Binding(
                                get: { colorPopoverWsId == ws.id },
                                set: { if !$0 { colorPopoverWsId = nil } }
                            ),
                            arrowEdge: .trailing
                        ) {
                            WorkspaceFolderColorPopover(workspace: ws, appState: appState) {
                                colorPopoverWsId = nil
                            }
                        }
                        .popover(
                            isPresented: Binding(
                                get: { renamePopoverWsId == ws.id },
                                set: { if !$0 { renamePopoverWsId = nil } }
                            ),
                            arrowEdge: .trailing
                        ) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("RENAME WORKSPACE")
                                    .font(.system(size: 10, weight: .semibold))
                                    .tracking(0.6)
                                    .foregroundColor(CosmosUI.textMuted)
                                HStack(spacing: 6) {
                                    TextField("Workspace name", text: $renameDraft)
                                        .textFieldStyle(.plain)
                                        .font(.system(size: 12))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 5)
                                        .background(RoundedRectangle(cornerRadius: 5).fill(CosmosUI.bgRoot))
                                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(CosmosUI.borderStrong, lineWidth: 1))
                                        .frame(width: 170)
                                        .onSubmit {
                                            appState.renameWorkspace(ws.id, newName: renameDraft)
                                            renamePopoverWsId = nil
                                        }
                                    Button("Save") {
                                        appState.renameWorkspace(ws.id, newName: renameDraft)
                                        renamePopoverWsId = nil
                                    }
                                    .buttonStyle(CosmosPrimaryButtonStyle())
                                }
                            }
                            .padding(10)
                            .background(CosmosUI.bgSurface)
                            .preferredColorScheme(.dark)
                        }
                        .contextMenu {
                            Button("Switch to \(ws.name)") {
                                appState.selectWorkspace(ws.id)
                            }
                            Button("Rename Workspace...") {
                                renameDraft = ws.name
                                renamePopoverWsId = ws.id
                            }
                            Button("Folder Color...") {
                                colorPopoverWsId = ws.id
                            }
                            if appState.workspaces.count > 1 {
                                Divider()
                                Button("Delete Workspace", role: .destructive) {
                                    if appState.confirmCloseAlert(
                                        message: "Delete workspace \"\(ws.name)\"?",
                                        detail: "This removes the workspace and closes its tabs."
                                    ) {
                                        appState.deleteWorkspace(ws.id)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 4)

            CosmosIconButton(systemImage: "square.stack.3d.up", help: "Environment Inspector", size: 12, boxSize: 28, tooltipPlacement: .trailing) {
                appState.activeSheet = .environmentInspector()
            }
            CosmosIconButton(systemImage: "stethoscope", help: "System Doctor", size: 12, boxSize: 28, tooltipPlacement: .trailing) {
                appState.activeSheet = .doctor
            }
            CosmosIconButton(
                systemImage: appState.focusMode ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                help: appState.focusMode ? "Exit Focus Mode" : "Focus Mode",
                size: 12,
                boxSize: 28,
                active: appState.focusMode,
                tooltipPlacement: .trailing
            ) {
                appState.focusMode.toggle()
            }
            CosmosIconButton(systemImage: "gearshape", help: "Settings (Cmd+,)", size: 12, boxSize: 28, tooltipPlacement: .trailing) {
                appState.activeSheet = .settings
            }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            CosmosUI.chromeSurface(
                translucent: appState.settings.translucentChrome,
                opacity: appState.settings.terminalOpacity
            )
        )
    }
}

public struct SidebarView: View {
    @ObservedObject public var appState: AppState
    @State private var workspacesExpanded = true
    @State private var profilesExpanded = false
    @State private var showingNewWorkspace = false
    @State private var newWorkspaceName = ""
    @State private var hoveredWorkspaceId: String?
    @State private var renamingWorkspaceId: String?
    @State private var workspaceRenameDraft = ""
    @State private var colorPopoverWorkspaceId: String?
    @State private var hoveredProfileId: String?

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("Terminal Cosmos")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(CosmosUI.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                CosmosIconButton(systemImage: "magnifyingglass", help: "Command Palette (Cmd+Shift+P)", size: 11.5, boxSize: 22) {
                    appState.activeSheet = .commandPalette
                }
                CosmosIconButton(systemImage: "sidebar.left", help: "Collapse Left Panel (Cmd+B)", size: 12, boxSize: 22) {
                    appState.toggleSidebar()
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            Rectangle()
                .fill(CosmosUI.border)
                .frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // WORKSPACES (Accordion, default open)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            Button {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    workspacesExpanded.toggle()
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: workspacesExpanded ? "chevron.down" : "chevron.right")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundColor(CosmosUI.textMuted)
                                        .frame(width: 10)
                                    Text("WORKSPACES")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.6)
                                        .foregroundColor(CosmosUI.textMuted)
                                    if !workspacesExpanded {
                                        Text("(\(appState.workspaces.count))")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundColor(CosmosUI.textMuted)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            CosmosIconButton(systemImage: "plus", help: "New Workspace", size: 11, boxSize: 20) {
                                workspacesExpanded = true
                                showingNewWorkspace.toggle()
                            }
                        }
                        .padding(.horizontal, 6)

                        if workspacesExpanded {
                            if showingNewWorkspace {
                                HStack(spacing: 4) {
                                    TextField("Workspace name...", text: $newWorkspaceName)
                                        .textFieldStyle(.plain)
                                        .font(.system(size: 12))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 5)
                                        .background(RoundedRectangle(cornerRadius: 5).fill(CosmosUI.bgRoot))
                                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(CosmosUI.borderStrong, lineWidth: 1))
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
                                    .buttonStyle(CosmosPrimaryButtonStyle())
                                }
                                .padding(.horizontal, 4)
                                .padding(.bottom, 4)
                            }

                            ForEach(appState.workspaces) { ws in
                            let isActive = ws.id == appState.activeWorkspaceId
                            let isHovered = hoveredWorkspaceId == ws.id
                            let folderColor = Color(hexString: ws.resolvedColorHex) ?? CosmosUI.accent

                            HStack(spacing: 7) {
                                Image(systemName: "folder.fill")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(folderColor)

                                if renamingWorkspaceId == ws.id {
                                    TextField("Workspace name", text: $workspaceRenameDraft)
                                        .textFieldStyle(.plain)
                                        .font(.system(size: 12))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(RoundedRectangle(cornerRadius: 4).fill(CosmosUI.bgRoot))
                                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(CosmosUI.accent, lineWidth: 1))
                                        .onSubmit {
                                            appState.renameWorkspace(ws.id, newName: workspaceRenameDraft)
                                            renamingWorkspaceId = nil
                                        }
                                        .onExitCommand {
                                            renamingWorkspaceId = nil
                                        }
                                } else {
                                    Text(ws.name)
                                        .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                                        .foregroundColor(isActive ? CosmosUI.textPrimary : CosmosUI.textSecondary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                if isHovered && renamingWorkspaceId != ws.id {
                                    HStack(spacing: 2) {
                                        CosmosIconButton(
                                            systemImage: "paintpalette",
                                            help: "Folder Color",
                                            size: 10.5,
                                            boxSize: 20
                                        ) {
                                            colorPopoverWorkspaceId = ws.id
                                        }
                                        CosmosIconButton(
                                            systemImage: "pencil",
                                            help: "Rename Workspace",
                                            size: 10.5,
                                            boxSize: 20
                                        ) {
                                            workspaceRenameDraft = ws.name
                                            renamingWorkspaceId = ws.id
                                        }
                                        if appState.workspaces.count > 1 {
                                            CosmosIconButton(
                                                systemImage: "trash",
                                                help: "Delete Workspace",
                                                size: 10.5,
                                                boxSize: 20,
                                                tint: CosmosUI.danger
                                            ) {
                                                if appState.confirmCloseAlert(
                                                    message: "Delete workspace \"\(ws.name)\"?",
                                                    detail: "This removes the workspace and closes its tabs."
                                                ) {
                                                    appState.deleteWorkspace(ws.id)
                                                }
                                            }
                                        }
                                    }
                                } else if renamingWorkspaceId != ws.id {
                                    Text("\(ws.tabs.count)")
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundColor(CosmosUI.textMuted)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(isActive ? CosmosUI.bgActive : (isHovered ? CosmosUI.bgHover : Color.clear))
                            )
                            .contentShape(Rectangle())
                            .onHover { hoveredWorkspaceId = $0 ? ws.id : nil }
                            .onTapGesture(count: 2) {
                                workspaceRenameDraft = ws.name
                                renamingWorkspaceId = ws.id
                            }
                            .onTapGesture {
                                if renamingWorkspaceId != ws.id {
                                    appState.selectWorkspace(ws.id)
                                }
                            }
                            .popover(
                                isPresented: Binding(
                                    get: { colorPopoverWorkspaceId == ws.id },
                                    set: { if !$0 { colorPopoverWorkspaceId = nil } }
                                ),
                                arrowEdge: .trailing
                            ) {
                                WorkspaceFolderColorPopover(workspace: ws, appState: appState) {
                                    colorPopoverWorkspaceId = nil
                                }
                            }
                            .contextMenu {
                                Button("Rename Workspace") {
                                    workspaceRenameDraft = ws.name
                                    renamingWorkspaceId = ws.id
                                }
                                Button("Folder Color...") {
                                    colorPopoverWorkspaceId = ws.id
                                }
                                if appState.workspaces.count > 1 {
                                    Divider()
                                    Button("Delete Workspace", role: .destructive) {
                                        if appState.confirmCloseAlert(
                                            message: "Delete workspace \"\(ws.name)\"?",
                                            detail: "This removes the workspace and closes its tabs."
                                        ) {
                                            appState.deleteWorkspace(ws.id)
                                        }
                                    }
                                }
                            }
                        }
                        }
                    }

                    // SHELL PROFILES (Accordion, default closed)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            Button {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    profilesExpanded.toggle()
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: profilesExpanded ? "chevron.down" : "chevron.right")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundColor(CosmosUI.textMuted)
                                        .frame(width: 10)
                                    Text("SHELL PROFILES")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .tracking(0.6)
                                        .foregroundColor(CosmosUI.textMuted)
                                    if !profilesExpanded {
                                        Text("(\(appState.profiles.filter(\.available).count))")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundColor(CosmosUI.textMuted)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            CosmosIconButton(systemImage: "arrow.clockwise", help: "Refresh Native Shell Discovery", size: 10.5, boxSize: 20) {
                                appState.refreshProfiles()
                            }
                            CosmosIconButton(systemImage: "plus", help: "New Custom Profile", size: 11, boxSize: 20) {
                                appState.activeSheet = .profileEditor(nil)
                            }
                        }
                        .padding(.horizontal, 6)

                        if profilesExpanded {
                            ForEach(appState.profiles) { profile in
                            let isHovered = hoveredProfileId == profile.id
                            let isDefault = profile.id == appState.defaultProfileId
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(Color(hexString: profile.resolvedAccentHex) ?? CosmosUI.accent)
                                    .frame(width: 7, height: 7)
                                    .opacity(profile.available ? 1.0 : 0.35)

                                CosmosShellBadge(profile.shell.badge)

                                Text(isDefault ? "\(profile.name) ★" : profile.name)
                                    .font(.system(size: 12))
                                    .foregroundColor(profile.available ? (isHovered ? CosmosUI.textPrimary : CosmosUI.textSecondary) : CosmosUI.textMuted)
                                    .lineLimit(1)

                                Spacer(minLength: 4)

                                if isHovered {
                                    HStack(spacing: 2) {
                                        if profile.available {
                                            CosmosIconButton(systemImage: "rectangle.split.2x1", help: "Split Right with \(profile.name)", size: 10.5, boxSize: 20) {
                                                appState.splitFocusedPane(direction: .horizontal, profileId: profile.id)
                                            }
                                        }
                                        CosmosIconButton(systemImage: "pencil", help: "Edit Profile", size: 10.5, boxSize: 20) {
                                            appState.activeSheet = .profileEditor(profile)
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(isHovered && profile.available ? CosmosUI.bgHover : Color.clear)
                            )
                            .contentShape(Rectangle())
                            .opacity(profile.available ? 1.0 : 0.55)
                            .onHover { hoveredProfileId = $0 ? profile.id : nil }
                            .onTapGesture {
                                guard profile.available else { return }
                                appState.openNewTab(profileId: profile.id)
                            }
                            .help(profile.available ? "\(profile.name)\n\(profile.executablePath)\nClick to open tab" : (profile.unavailableReason ?? "Unavailable"))
                            .contextMenu {
                                Button("Launch in New Tab") {
                                    appState.openNewTab(profileId: profile.id)
                                }
                                .disabled(!profile.available)

                                Button("Split Right with Profile") {
                                    appState.splitFocusedPane(direction: .horizontal, profileId: profile.id)
                                }
                                .disabled(!profile.available)

                                Button("Set as Default Profile") {
                                    appState.setDefaultProfile(profile.id)
                                }
                                .disabled(!profile.available)

                                Divider()

                                Button("Edit Profile") {
                                    appState.activeSheet = .profileEditor(profile)
                                }

                                if !profile.isBuiltin {
                                    Button("Delete Profile", role: .destructive) {
                                        appState.deleteProfile(profile.id)
                                    }
                                }
                            }
                        }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 10)
            }

            // TOOLS & APP FOOTER
            VStack(alignment: .leading, spacing: 3) {
                Rectangle()
                    .fill(CosmosUI.border)
                    .frame(height: 1)
                    .padding(.bottom, 6)

                Text("TOOLS & APP")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.6)
                    .foregroundColor(CosmosUI.textMuted)
                    .padding(.horizontal, 6)
                    .padding(.bottom, 2)

                SidebarToolRow(title: "Environment Inspector", icon: "square.stack.3d.up") {
                    appState.activeSheet = .environmentInspector()
                }
                SidebarToolRow(title: "System Doctor", icon: "stethoscope") {
                    appState.activeSheet = .doctor
                }
                SidebarToolRow(
                    title: appState.focusMode ? "Exit Focus Mode" : "Focus Mode",
                    icon: appState.focusMode ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                ) {
                    appState.focusMode.toggle()
                }
                SidebarToolRow(title: "Settings & Appearance", icon: "gearshape") {
                    appState.activeSheet = .settings
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 10)
        }
        .background(
            CosmosUI.chromeSurface(
                translucent: appState.settings.translucentChrome,
                opacity: appState.settings.terminalOpacity
            )
        )
    }
}

private struct SidebarToolRow: View {
    let title: String
    let icon: String
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 11.5))
                    .frame(width: 16)
                    .foregroundColor(hovered ? CosmosUI.accent : CosmosUI.textSecondary)
                Text(title)
                    .font(.system(size: 12))
                    .foregroundColor(hovered ? CosmosUI.textPrimary : CosmosUI.textSecondary)
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(hovered ? CosmosUI.bgHover : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

public struct TabBarView: View {
    @ObservedObject public var appState: AppState
    @State private var renamingTabId: String?
    @State private var renameDraft: String = ""
    @State private var draggingTabId: String?
    @State private var showingNewTabPopover = false
    @State private var contextMenuTabId: String?

    public var body: some View {
        HStack(alignment: .center, spacing: 11) {
            AppLogoView(size: 26)
                .contentShape(Rectangle())
                .cosmosTooltip("Terminal Cosmos", placement: .bottom)
                .padding(.leading, 11)

            Rectangle()
                .fill(CosmosUI.border)
                .frame(width: 1, height: 22)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    if let ws = appState.activeWorkspace {
                        ForEach(Array(ws.tabs.enumerated()), id: \.element.tabId) { index, tab in
                            TabItemChip(
                                tab: tab,
                                index: index,
                                isActive: tab.tabId == appState.activeTab?.tabId,
                                appState: appState,
                                renamingTabId: $renamingTabId,
                                renameDraft: $renameDraft,
                                draggingTabId: $draggingTabId,
                                contextMenuTabId: $contextMenuTabId
                            )
                        }
                    }

                    // Trailing + and v dropdown right after tabs (matching Windows TabBar)
                    HStack(spacing: 2) {
                        CosmosIconButton(systemImage: "plus", help: "New Tab (Cmd+T)", size: 12, boxSize: 26) {
                            appState.openNewTab()
                        }

                        CosmosIconButton(
                            systemImage: "chevron.down",
                            help: "New Tab with Shell & Color Theme...",
                            size: 10.5,
                            boxSize: 22,
                            active: showingNewTabPopover
                        ) {
                            showingNewTabPopover.toggle()
                        }
                        .popover(isPresented: $showingNewTabPopover, arrowEdge: .bottom) {
                            NewTabPopoverView(appState: appState) {
                                showingNewTabPopover = false
                            }
                        }
                    }
                    .padding(.leading, 2)
                }
                .padding(.trailing, 4)
            }
            .frame(height: 30)

            Spacer(minLength: 4)

            UpdateBadgePill(appState: appState)

            HStack(spacing: 3) {
                CosmosIconButton(
                    systemImage: "rectangle.split.2x1",
                    help: "Split Right (Cmd+D)",
                    size: 11.5,
                    boxSize: 26
                ) {
                    appState.splitFocusedPane(direction: .horizontal)
                }
                CosmosIconButton(
                    systemImage: "rectangle.split.1x2",
                    help: "Split Down (Cmd+Shift+D)",
                    size: 11.5,
                    boxSize: 26
                ) {
                    appState.splitFocusedPane(direction: .vertical)
                }
                CosmosIconButton(
                    systemImage: "magnifyingglass",
                    help: "Find in Terminal (Cmd+F)",
                    size: 11.5,
                    boxSize: 26,
                    active: appState.showSearchBar
                ) {
                    appState.showSearchBar.toggle()
                }
                CosmosIconButton(
                    systemImage: "square.grid.2x2",
                    help: "Workspace Exposé (Cmd+Shift+O)",
                    size: 11.5,
                    boxSize: 26,
                    active: appState.activeSheet == .expose
                ) {
                    appState.activeSheet = .expose
                }
                CosmosIconButton(
                    systemImage: "arrow.up.left.and.arrow.down.right",
                    help: "Focus Mode",
                    size: 11.5,
                    boxSize: 26,
                    active: appState.focusMode
                ) {
                    appState.focusMode.toggle()
                }
            }
            .padding(.trailing, 10)
        }
        .frame(height: 44)
        .background(
            CosmosUI.chromeSurface(
                translucent: appState.settings.translucentChrome,
                opacity: appState.settings.terminalOpacity
            )
        )
    }
}

private struct UpdateBadgePill: View {
    @ObservedObject var appState: AppState
    @State private var hovered = false

    var body: some View {
        switch appState.updateStatus {
        case .available(let release):
            Button {
                appState.installAvailableUpdate()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                    Text("Update available · v\(release.version)")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundColor(hovered ? Color.white : CosmosUI.accent)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(hovered ? CosmosUI.accentStrong : CosmosUI.accent.opacity(0.16))
                )
                .overlay(
                    Capsule()
                        .stroke(CosmosUI.accent.opacity(hovered ? 0.95 : 0.55), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .cosmosTooltip("New release \(release.tagName) is available. Click to download, install, and restart.")

        case .downloading(let release, let progress):
            let pctText = progress.map { "\(Int(($0 * 100).rounded()))%" } ?? "..."
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.7)
                Text("Updating v\(release.version) (\(pctText))")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(CosmosUI.textPrimary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(CosmosUI.accent.opacity(0.12))
                        if let progress {
                            Capsule()
                                .fill(CosmosUI.accent.opacity(0.28))
                                .frame(width: max(8, geo.size.width * CGFloat(progress)))
                        }
                    }
                }
            )
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(CosmosUI.accent.opacity(0.45), lineWidth: 1)
            )
            .help("Downloading \(release.assetName) in the background...")

        case .installing(let release):
            HStack(spacing: 5) {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.7)
                Text("Installing v\(release.version) & restarting...")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(CosmosUI.success)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(CosmosUI.success.opacity(0.14)))
            .overlay(Capsule().stroke(CosmosUI.success.opacity(0.45), lineWidth: 1))

        case .failed(let message, let release):
            if let release {
                Button {
                    appState.installAvailableUpdate()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10.5))
                        Text("Update failed · Retry v\(release.version)")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundColor(CosmosUI.warning)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(CosmosUI.warning.opacity(hovered ? 0.24 : 0.14)))
                    .overlay(Capsule().stroke(CosmosUI.warning.opacity(0.55), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 }
                .cosmosTooltip("Update failed: \(message). Click to retry.")
            }

        case .idle, .checking, .upToDate:
            EmptyView()
        }
    }
}

private struct TabItemChip: View {
    let tab: WorkspaceTab
    let index: Int
    let isActive: Bool
    @ObservedObject var appState: AppState
    @Binding var renamingTabId: String?
    @Binding var renameDraft: String
    @Binding var draggingTabId: String?
    @Binding var contextMenuTabId: String?

    private var paneIds: [String] { tab.layout.allPaneIds }

    var body: some View {
        let isSleeping = appState.isTabSleeping(tab)
        if let primarySession = paneIds.compactMap({ appState.sessions[$0] }).first {
            TabItemChipContent(
                tab: tab,
                index: index,
                isActive: isActive,
                isSleeping: isSleeping,
                appState: appState,
                primarySession: primarySession,
                renamingTabId: $renamingTabId,
                renameDraft: $renameDraft,
                draggingTabId: $draggingTabId,
                contextMenuTabId: $contextMenuTabId
            )
        } else {
            TabItemChipFallback(
                tab: tab,
                index: index,
                isActive: isActive,
                isSleeping: isSleeping,
                appState: appState,
                renamingTabId: $renamingTabId,
                renameDraft: $renameDraft,
                draggingTabId: $draggingTabId,
                contextMenuTabId: $contextMenuTabId
            )
        }
    }
}

private struct TabItemChipFallback: View {
    let tab: WorkspaceTab
    let index: Int
    let isActive: Bool
    let isSleeping: Bool
    @ObservedObject var appState: AppState
    @Binding var renamingTabId: String?
    @Binding var renameDraft: String
    @Binding var draggingTabId: String?
    @Binding var contextMenuTabId: String?

    private var firstPanePath: String? {
        tab.layout.allPaneIds.first.flatMap { tab.layout.findPane($0)?.cwd }
    }

    private var displayTitle: String {
        let base = tab.customTitle
            ? tab.title
            : (AppState.folderDisplayName(for: firstPanePath) ?? tab.title)
        let count = tab.layout.allPaneIds.count
        return count > 1 ? "\(base) (\(count))" : base
    }

    var body: some View {
        TabItemChipBody(
            tab: tab,
            index: index,
            isActive: isActive,
            isSleeping: isSleeping,
            appState: appState,
            displayTitle: displayTitle,
            fullPath: firstPanePath,
            hasUnread: false,
            activityKind: .idle,
            activityLevel: 0,
            activitySummary: nil,
            renamingTabId: $renamingTabId,
            renameDraft: $renameDraft,
            draggingTabId: $draggingTabId,
            contextMenuTabId: $contextMenuTabId
        )
    }
}

private struct TabItemChipContent: View {
    let tab: WorkspaceTab
    let index: Int
    let isActive: Bool
    let isSleeping: Bool
    @ObservedObject var appState: AppState
    @ObservedObject var primarySession: LiveTerminalSession
    @Binding var renamingTabId: String?
    @Binding var renameDraft: String
    @Binding var draggingTabId: String?
    @Binding var contextMenuTabId: String?

    private var paneIds: [String] { tab.layout.allPaneIds }

    private var tabSessions: [LiveTerminalSession] {
        paneIds.compactMap { appState.sessions[$0] }
    }

    private var displayTitle: String {
        let base: String
        if tab.customTitle {
            base = tab.title
        } else {
            base = AppState.folderDisplayName(for: primarySession.cwd.path)
                ?? (tab.title.isEmpty ? primarySession.profile.name : tab.title)
        }
        return paneIds.count > 1 ? "\(base) (\(paneIds.count))" : base
    }

    private var hasUnread: Bool {
        tabSessions.contains { $0.unreadActivity }
    }

    private var aggregatedProgress: TerminalProgressState? {
        TerminalProgressState.mostProminent(in: tabSessions.compactMap { $0.progress })
    }

    private var isZoomed: Bool {
        paneIds.count > 1 && appState.zoomedPaneByTabId[tab.tabId].map { paneIds.contains($0) } == true
    }

    private var isBroadcasting: Bool {
        paneIds.count > 1 && (appState.broadcastPaneIdsByTabId[tab.tabId]?.intersection(Set(paneIds)).count ?? 0) > 1
    }

    private var aggregatedPorts: [UInt16] {
        var set = Set<UInt16>()
        for s in tabSessions {
            for p in s.listeningPorts { set.insert(p) }
        }
        return set.sorted()
    }

    private var detectedActivity: (kind: TabActivityKind, level: Double, summary: String?) {
        guard appState.settings.showTabActivityIndicators else {
            return (.idle, 0.0, nil)
        }
        var bestKind: TabActivityKind = primarySession.activityKind
        var maxLevel: Double = primarySession.activityLevel
        var summary: String? = primarySession.foregroundProcessSummary
        for session in tabSessions {
            maxLevel = max(maxLevel, session.activityLevel)
            if bestKind == .idle && session.activityKind != .idle {
                bestKind = session.activityKind
                summary = session.foregroundProcessSummary
            }
        }
        return (bestKind, maxLevel, summary)
    }

    var body: some View {
        let activity = detectedActivity
        TabItemChipBody(
            tab: tab,
            index: index,
            isActive: isActive,
            isSleeping: isSleeping,
            appState: appState,
            displayTitle: displayTitle,
            fullPath: primarySession.cwd.path,
            hasUnread: hasUnread,
            isZoomed: isZoomed,
            isBroadcasting: isBroadcasting,
            listeningPorts: aggregatedPorts,
            progress: aggregatedProgress,
            activityKind: activity.kind,
            activityLevel: activity.level,
            activitySummary: activity.summary,
            renamingTabId: $renamingTabId,
            renameDraft: $renameDraft,
            draggingTabId: $draggingTabId,
            contextMenuTabId: $contextMenuTabId
        )
    }
}

private struct TabItemChipBody: View {
    let tab: WorkspaceTab
    let index: Int
    let isActive: Bool
    var isSleeping: Bool = false
    @ObservedObject var appState: AppState
    let displayTitle: String
    let fullPath: String?
    let hasUnread: Bool
    var isZoomed: Bool = false
    var isBroadcasting: Bool = false
    var listeningPorts: [UInt16] = []
    var progress: TerminalProgressState? = nil
    let activityKind: TabActivityKind
    let activityLevel: Double
    let activitySummary: String?
    @Binding var renamingTabId: String?
    @Binding var renameDraft: String
    @Binding var draggingTabId: String?
    @Binding var contextMenuTabId: String?

    @State private var hovered = false

    private var paneIds: [String] { tab.layout.allPaneIds }

    private var accentColor: Color {
        if let hex = tab.colorHex, let c = Color(hexString: hex) {
            return c
        }
        if let firstThemeId = paneIds.first.flatMap({ tab.layout.findPane($0)?.themeId }) {
            return TerminalThemePreset.preset(for: firstThemeId).accent.swiftUIColor
        }
        return CosmosUI.accent
    }

    private var tabTooltip: String {
        var lines: [String] = []
        if let fullPath, !fullPath.isEmpty {
            lines.append(fullPath)
        }
        if isSleeping {
            lines.append("Sleeping to save memory & CPU (click to wake)")
        }
        if let activitySummary, !activitySummary.isEmpty {
            lines.append("\(activityKind.label): \(activitySummary)")
        }
        if !listeningPorts.isEmpty {
            lines.append("Listening: " + listeningPorts.map { ":\($0)" }.joined(separator: ", "))
        }
        if isBroadcasting {
            lines.append("Broadcast input active")
        }
        if let progress, progress.kind != .hidden {
            switch progress.kind {
            case .indeterminate:
                lines.append("Progress: working…")
            case .paused:
                lines.append("Progress: paused (\(progress.percent ?? 0)%)")
            case .error:
                lines.append("Progress: error (\(progress.percent ?? 100)%)")
            case .normal:
                lines.append("Progress: \(progress.percent ?? 0)%")
            case .hidden:
                break
            }
        }
        return lines.isEmpty ? "Terminal tab" : lines.joined(separator: "\n")
    }

    var body: some View {
        let glowColor = activityKind != .idle ? activityKind.tintColor : accentColor
        let glowIntensity = activityLevel

        HStack(spacing: 6) {
            HStack(spacing: 6) {
                if isSleeping {
                    Image(systemName: "moon.zzz.fill")
                        .font(.system(size: 10.5))
                        .foregroundColor(Color(hex: 0x94A3B8))
                } else {
                    TabActivityIconView(
                        kind: activityKind,
                        accentColor: accentColor,
                        activityLevel: glowIntensity
                    )
                }

                if tab.pinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9))
                        .foregroundColor(CosmosUI.accent)
                }

                if isZoomed {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(CosmosUI.accent)
                        .cosmosTooltip("Pane zoomed in this tab")
                }

                if isBroadcasting {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(CosmosUI.warning)
                        .cosmosTooltip("Broadcast input active in this tab")
                }

                if renamingTabId == tab.tabId {
                    TextField("Tab Title", text: $renameDraft)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .frame(width: 116)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(CosmosUI.bgElevated))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(CosmosUI.accent, lineWidth: 1))
                        .onSubmit {
                            appState.renameTab(tab.tabId, newTitle: renameDraft)
                            renamingTabId = nil
                        }
                } else {
                    Text(displayTitle)
                        .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                        .foregroundColor(
                            isActive
                                ? CosmosUI.textPrimary
                                : (hovered ? CosmosUI.textPrimary : (isSleeping ? CosmosUI.textMuted : CosmosUI.textSecondary))
                        )
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle())
            .cosmosTooltip(tabTooltip)

            if hasUnread && !isActive {
                Circle()
                    .fill(CosmosUI.accent)
                    .frame(width: 6, height: 6)
                    .cosmosTooltip("Unread terminal output")
            }

            if hovered || isActive {
                CosmosIconButton(
                    systemImage: "doc.on.doc",
                    help: "Duplicate Tab (Cmd+Shift+T)",
                    size: 9.5,
                    boxSize: 18
                ) {
                    appState.duplicateTab(tab.tabId)
                }
            }

            if !tab.pinned {
                CosmosIconButton(
                    systemImage: "xmark",
                    help: "Close Tab",
                    size: 9,
                    boxSize: 18,
                    tint: CosmosUI.textMuted
                ) {
                    appState.closeTab(tab.tabId)
                }
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 28)
        .frame(maxWidth: 230)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(
                        isActive
                            ? CosmosUI.activeTabSurface(
                                translucent: appState.settings.translucentChrome,
                                opacity: appState.settings.terminalOpacity
                            )
                            : (hovered ? CosmosUI.bgHover.opacity(0.85) : Color.clear)
                    )

                if glowIntensity > 0.02 {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(glowColor.opacity(0.05 + 0.16 * glowIntensity))
                }
            }
        )
        .overlay(alignment: .bottom) {
            if let progress, progress.kind != .hidden {
                CosmosOscProgressBar(
                    progress: progress,
                    accentColor: glowColor,
                    height: 2.2,
                    isPaused: !appState.isAppVisible
                )
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(
                    glowIntensity > 0.02
                        ? glowColor.opacity(0.24 + 0.56 * glowIntensity)
                        : (isActive ? CosmosUI.borderStrong : Color.clear),
                    lineWidth: 1
                )
        )
        .shadow(
            color: glowIntensity > 0.02 ? glowColor.opacity(0.18 + 0.50 * glowIntensity) : Color.clear,
            radius: glowIntensity > 0.02 ? (2.5 + 7.5 * glowIntensity) : 0
        )
        .animation(.easeOut(duration: 0.14), value: glowIntensity)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture(count: 2) {
            renameDraft = displayTitle
            renamingTabId = tab.tabId
        }
        .onTapGesture {
            appState.selectTab(tab.tabId)
        }
        .onDrag {
            draggingTabId = tab.tabId
            return NSItemProvider(object: tab.tabId as NSString)
        }
        .onDrop(of: [.text], isTargeted: nil) { _ in
            guard let dragging = draggingTabId,
                  let ws = appState.activeWorkspace,
                  let fromIdx = ws.tabs.firstIndex(where: { $0.tabId == dragging }) else {
                draggingTabId = nil
                return false
            }
            appState.reorderTabs(fromIndex: fromIdx, toIndex: index)
            draggingTabId = nil
            return true
        }
        .popover(
            isPresented: Binding(
                get: { contextMenuTabId == tab.tabId },
                set: { if !$0 { contextMenuTabId = nil } }
            ),
            arrowEdge: .bottom
        ) {
            TabOptionsPopoverView(
                tab: tab,
                appState: appState,
                onStartRename: {
                    contextMenuTabId = nil
                    renameDraft = tab.title
                    renamingTabId = tab.tabId
                },
                onClosePopover: { contextMenuTabId = nil }
            )
        }
        .contextMenu {
            Button("Tab Theme & Quick Settings...") {
                contextMenuTabId = tab.tabId
            }
            Divider()
            Button("Rename Tab") {
                renameDraft = tab.title
                renamingTabId = tab.tabId
            }
            Button(tab.pinned ? "Unpin Tab" : "Pin Tab") {
                appState.togglePinTab(tab.tabId)
            }
            Button("Duplicate Tab") {
                appState.duplicateTab(tab.tabId)
            }
            if isSleeping {
                Button("Wake Tab") {
                    appState.wakeTab(tab.tabId)
                }
            } else {
                Button("Sleep Tab (Save Memory)") {
                    appState.sleepTab(tab.tabId)
                }
            }
            Divider()
            Menu("Color Theme (This Tab)") {
                Button("App Default") {
                    appState.setTabTheme(tab.tabId, themeId: nil)
                }
                Divider()
                ForEach(TerminalThemePreset.allPresets) { preset in
                    Button(preset.label) {
                        appState.setTabTheme(tab.tabId, themeId: preset.id)
                    }
                }
            }
            Divider()
            Button("Close Other Tabs") {
                appState.closeOtherTabs(keeping: tab.tabId)
            }
            if !tab.pinned {
                Button("Close Tab", role: .destructive) {
                    appState.closeTab(tab.tabId)
                }
            }
        }
    }
}

private struct NewTabPopoverView: View {
    @ObservedObject var appState: AppState
    let onDismiss: () -> Void
    @State private var selectedThemeId: String = ""

    var body: some View {
        let previewPreset = TerminalThemePreset.preset(
            for: selectedThemeId.isEmpty ? appState.settings.themeId : selectedThemeId
        )
        VStack(alignment: .leading, spacing: 10) {
            Text("COLOR PROFILE")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundColor(CosmosUI.textMuted)

            HStack(spacing: 8) {
                Text(">_")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(previewPreset.foreground.swiftUIColor)
                    .frame(width: 26, height: 22)
                    .background(RoundedRectangle(cornerRadius: 4).fill(previewPreset.background.swiftUIColor))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(previewPreset.accent.swiftUIColor, lineWidth: 1.5))

                Picker("Color Profile", selection: $selectedThemeId) {
                    Text("App Default (\(TerminalThemePreset.preset(for: appState.settings.themeId).shortLabel))").tag("")
                    Section("Developer") {
                        ForEach(TerminalThemePreset.allPresets.filter { $0.group == .developer }) { preset in
                            Text(preset.label).tag(preset.id)
                        }
                    }
                    Section("macOS Classic") {
                        ForEach(TerminalThemePreset.allPresets.filter { $0.group == .macOSClassic }) { preset in
                            Text(preset.label).tag(preset.id)
                        }
                    }
                }
                .labelsHidden()
            }

            Divider()

            Text("LAUNCH SHELL TAB")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundColor(CosmosUI.textMuted)

            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(appState.profiles.filter(\.available)) { profile in
                        Button {
                            appState.openNewTab(
                                profileId: profile.id,
                                themeId: selectedThemeId.isEmpty ? nil : selectedThemeId
                            )
                            onDismiss()
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(Color(hexString: profile.resolvedAccentHex) ?? CosmosUI.accent)
                                    .frame(width: 7, height: 7)
                                Text(profile.name)
                                    .font(.system(size: 12))
                                    .foregroundColor(CosmosUI.textPrimary)
                                Spacer()
                                CosmosShellBadge(profile.shell.badge)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 6).fill(CosmosUI.bgElevated.opacity(0.6)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 240)

            Divider()

            Button {
                appState.duplicateActiveTab()
                onDismiss()
            } label: {
                Label("Duplicate Active Tab", systemImage: "doc.on.doc")
                    .font(.system(size: 12))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(CosmosSecondaryButtonStyle())
        }
        .padding(12)
        .frame(width: 295)
        .background(CosmosUI.bgSurface)
        .preferredColorScheme(.dark)
    }
}

private struct TabOptionsPopoverView: View {
    let tab: WorkspaceTab
    @ObservedObject var appState: AppState
    let onStartRename: () -> Void
    let onClosePopover: () -> Void

    private var currentThemeId: String? {
        tab.layout.allPaneIds.first.flatMap { tab.layout.findPane($0)?.themeId }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                Button("Rename", action: onStartRename)
                    .buttonStyle(CosmosSecondaryButtonStyle())
                Button("Duplicate") {
                    appState.duplicateTab(tab.tabId)
                    onClosePopover()
                }
                .buttonStyle(CosmosSecondaryButtonStyle())
                Button("Split Right") {
                    if let pid = tab.layout.allPaneIds.first {
                        appState.splitPane(pid, direction: .horizontal)
                    }
                    onClosePopover()
                }
                .buttonStyle(CosmosSecondaryButtonStyle())
                Button("Split Down") {
                    if let pid = tab.layout.allPaneIds.first {
                        appState.splitPane(pid, direction: .vertical)
                    }
                    onClosePopover()
                }
                .buttonStyle(CosmosSecondaryButtonStyle())
                Button(appState.isTabSleeping(tab) ? "Wake Tab" : "Sleep Tab") {
                    if appState.isTabSleeping(tab) {
                        appState.wakeTab(tab.tabId)
                    } else {
                        appState.sleepTab(tab.tabId)
                    }
                    onClosePopover()
                }
                .buttonStyle(CosmosSecondaryButtonStyle())
                Button(tab.pinned ? "Unpin Tab" : "Pin Tab") {
                    appState.togglePinTab(tab.tabId)
                }
                .buttonStyle(CosmosSecondaryButtonStyle())
                if let firstPane = tab.layout.allPaneIds.first.flatMap({ tab.layout.findPane($0) }),
                   let profile = appState.profiles.first(where: { $0.id == firstPane.profileId }) {
                    Button("Edit Profile") {
                        onClosePopover()
                        appState.activeSheet = .profileEditor(profile)
                    }
                    .buttonStyle(CosmosSecondaryButtonStyle())
                }
            }

            Divider()

            Text("COLOR THEME (THIS TAB)")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundColor(CosmosUI.textMuted)

            ScrollView {
                ThemeSwatchGridPicker(
                    selectedThemeId: currentThemeId,
                    includeAppDefaultOption: true,
                    compact: true,
                    columnsCount: 2
                ) { newThemeId in
                    appState.setTabTheme(tab.tabId, themeId: newThemeId)
                }
            }
            .frame(maxHeight: 190)

            Divider()

            Text("TERMINAL WINDOW SETTINGS")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundColor(CosmosUI.textMuted)

            HStack {
                Text("Font Size")
                    .font(.system(size: 11.5))
                    .foregroundColor(CosmosUI.textSecondary)
                Spacer()
                Button("-") { appState.adjustFontSize(delta: -1) }
                    .buttonStyle(CosmosSecondaryButtonStyle())
                Text("\(Int(appState.settings.fontSize)) pt")
                    .font(.system(size: 11.5, design: .monospaced))
                    .frame(width: 44)
                Button("+") { appState.adjustFontSize(delta: 1) }
                    .buttonStyle(CosmosSecondaryButtonStyle())
            }

            HStack {
                Text("Opacity \(Int(appState.settings.terminalOpacity * 100))%")
                    .font(.system(size: 11.5))
                    .foregroundColor(CosmosUI.textSecondary)
                Slider(
                    value: Binding(
                        get: { appState.settings.terminalOpacity },
                        set: { val in
                            var updated = appState.settings
                            updated.terminalOpacity = val
                            appState.updateSettings(updated)
                        }
                    ),
                    in: 0.35...1.0,
                    step: 0.02
                )
            }

            Picker("Glass Backdrop", selection: Binding(
                get: { appState.settings.backdropEffect },
                set: { effect in
                    var updated = appState.settings
                    updated.backdropEffect = effect
                    if effect != .none && updated.terminalOpacity >= 0.99 {
                        updated.terminalOpacity = 0.82
                    }
                    appState.updateSettings(updated)
                }
            )) {
                ForEach(BackdropEffect.allCases) { eff in
                    Text(eff.label).tag(eff)
                }
            }
            .font(.system(size: 11.5))

            Divider()

            HStack {
                Button("All Settings...") {
                    onClosePopover()
                    appState.activeSheet = .settings
                }
                .buttonStyle(CosmosSecondaryButtonStyle())
                Spacer()
                if !tab.pinned {
                    Button("Close Tab") {
                        onClosePopover()
                        appState.closeTab(tab.tabId)
                    }
                    .buttonStyle(CosmosDangerButtonStyle())
                }
            }
        }
        .padding(12)
        .frame(width: 340)
        .background(CosmosUI.bgSurface)
        .preferredColorScheme(.dark)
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
                        .cosmosTooltip("Session state: \(session.state.rawValue.capitalized)", placement: .top)
                    Image(systemName: "terminal")
                        .font(.system(size: 10.5))
                        .foregroundColor(CosmosUI.accent)
                    Text(session.profile.shell.displayName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(CosmosUI.textPrimary)
                }

                if session.pid > 0 {
                    Text("PID \(session.pid)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(CosmosUI.textSecondary)
                }

                Text(session.cwd.path)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(CosmosUI.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 420, alignment: .leading)
                    .help("Working Directory: \(session.cwd.path) (source: \(session.cwd.source.rawValue))")

                Spacer()

                Button {
                    appState.activeSheet = .environmentInspector(initialMode: session.plan.envMode, initialTab: .variables)
                } label: {
                    Text("Env: \(session.plan.envMode.label)")
                        .font(.system(size: 11))
                        .foregroundColor(CosmosUI.textSecondary)
                }
                .buttonStyle(.plain)
                .cosmosTooltip("Open Environment Inspector", placement: .top)

                HStack(spacing: 4) {
                    Image(systemName: "checkmark.shield")
                        .font(.system(size: 10))
                        .foregroundColor(CosmosUI.success)
                    Text("libproc CWD")
                        .font(.system(size: 11))
                        .foregroundColor(CosmosUI.textSecondary)
                }
                .cosmosTooltip("Non-intrusive CWD inspection via macOS libproc", placement: .top)

                Button {
                    appState.activeSheet = .doctor
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "stethoscope")
                            .font(.system(size: 10))
                            .foregroundColor(CosmosUI.accent)
                        Text("PTY Ready")
                            .font(.system(size: 11))
                            .foregroundColor(CosmosUI.textSecondary)
                    }
                }
                .buttonStyle(.plain)
                .cosmosTooltip("Open System Doctor", placement: .top)

                Text("\(session.buffer.cols)×\(session.buffer.rows)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(CosmosUI.textMuted)
                    .cosmosTooltip("Terminal dimensions (columns × rows)", placement: .top)
            } else {
                Text("No Active Session")
                    .font(.system(size: 11))
                    .foregroundColor(CosmosUI.textSecondary)
                Spacer()
                Button {
                    appState.activeSheet = .doctor
                } label: {
                    Text("System Doctor")
                        .font(.system(size: 11))
                        .foregroundColor(CosmosUI.textSecondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(
            CosmosUI.chromeSurface(
                translucent: appState.settings.translucentChrome,
                opacity: appState.settings.terminalOpacity
            )
        )
    }

    private func statusColor(for state: SessionState) -> Color {
        switch state {
        case .running: return CosmosUI.success
        case .starting, .validating, .created: return CosmosUI.warning
        case .failed: return CosmosUI.danger
        case .closing, .exited: return CosmosUI.textSecondary
        }
    }
}

private struct MultilinePasteModal: View {
    let paste: PendingMultilinePaste
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture(perform: onCancel)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "doc.on.clipboard")
                        .foregroundColor(CosmosUI.warning)
                    Text("Confirm Multi-line Paste")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(CosmosUI.textPrimary)
                    Spacer()
                    CosmosIconButton(systemImage: "xmark", help: "Cancel", size: 11, boxSize: 22, action: onCancel)
                }

                CosmosInfoBox(
                    "Clipboard contains \(paste.lineCount) lines. Pasting may execute multiple commands immediately (tCosmos never appends Enter automatically).",
                    isWarning: true
                )

                ScrollView {
                    Text(String(paste.text.prefix(1200)))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(CosmosUI.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(10)
                }
                .frame(maxHeight: 170)
                .background(RoundedRectangle(cornerRadius: 6).fill(CosmosUI.bgRoot))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(CosmosUI.border, lineWidth: 1))

                HStack {
                    Spacer()
                    Button("Cancel", action: onCancel)
                        .buttonStyle(CosmosSecondaryButtonStyle())
                    Button("Paste \(paste.lineCount) Lines", action: onConfirm)
                        .buttonStyle(CosmosPrimaryButtonStyle())
                }
            }
            .padding(16)
            .frame(width: 520)
            .background(RoundedRectangle(cornerRadius: 12).fill(CosmosUI.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(CosmosUI.borderStrong, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.6), radius: 24, y: 12)
        }
    }
}

private struct WorkspaceFolderColorPopover: View {
    let workspace: Workspace
    @ObservedObject var appState: AppState
    let onDismiss: () -> Void

    @State private var customColor: Color = CosmosUI.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("WORKSPACE FOLDER COLOR")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.6)
                    .foregroundColor(CosmosUI.textMuted)
                Spacer()
                CosmosIconButton(systemImage: "xmark", help: "Close", size: 9.5, boxSize: 18, action: onDismiss)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                ForEach(Workspace.folderColorPalette, id: \.hex) { item in
                    let isSelected = workspace.resolvedColorHex.caseInsensitiveCompare(item.hex) == .orderedSame
                    let swatch = Color(hexString: item.hex) ?? CosmosUI.accent
                    Button {
                        appState.setWorkspaceColor(workspace.id, colorHex: item.hex)
                        onDismiss()
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 7)
                                .fill(CosmosUI.bgElevated)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .stroke(isSelected ? swatch : CosmosUI.borderStrong, lineWidth: isSelected ? 2 : 1)
                                )
                            Image(systemName: "folder.fill")
                                .font(.system(size: 13))
                                .foregroundColor(swatch)
                        }
                        .frame(width: 34, height: 30)
                    }
                    .buttonStyle(.plain)
                    .help(item.name)
                }
            }

            Rectangle().fill(CosmosUI.border).frame(height: 1)

            HStack(spacing: 8) {
                Text("Custom:")
                    .font(.system(size: 11.5))
                    .foregroundColor(CosmosUI.textSecondary)
                ColorPicker("", selection: $customColor, supportsOpacity: false)
                    .labelsHidden()
                    .onChange(of: customColor) { newColor in
                        if let hex = newColor.hexString {
                            appState.setWorkspaceColor(workspace.id, colorHex: hex)
                        }
                    }
                Spacer()
                Text(workspace.resolvedColorHex)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(CosmosUI.textMuted)
            }
        }
        .padding(12)
        .frame(width: 225)
        .background(CosmosUI.bgSurface)
        .preferredColorScheme(.dark)
        .onAppear {
            customColor = Color(hexString: workspace.resolvedColorHex) ?? CosmosUI.accent
        }
    }
}
