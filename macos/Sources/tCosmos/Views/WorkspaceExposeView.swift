import SwiftUI

public struct WorkspaceExposeSheetView: View {
    @ObservedObject public var appState: AppState
    @Environment(\.dismiss) private var dismiss

    private enum FilterMode: String, CaseIterable, Identifiable {
        case all = "All"
        case running = "Running"
        case errors = "Errors"
        case ports = "Listening Ports"

        var id: String { rawValue }
    }

    @State private var query: String = ""
    @State private var filter: FilterMode = .all

    @MainActor
    private struct ExposeCardItem: Identifiable {
        let id: String
        let workspace: Workspace
        let tab: WorkspaceTab
        let paneConfig: TerminalPaneConfig
        let paneIndex: Int
        let totalPanesInTab: Int
        let session: LiveTerminalSession?
        let isFocusedCard: Bool
        let previewLines: [String]

        var cwdPath: String {
            session?.cwd.path ?? paneConfig.cwd ?? ""
        }

        var cwdLeaf: String {
            AppState.folderDisplayName(for: cwdPath) ?? tab.title
        }

        var isRunningCommand: Bool {
            session?.commandRunning == true || (session?.activityKind != nil && session?.activityKind != .idle)
        }

        var hasError: Bool {
            session?.state == .failed || (session?.lastCommandExitCode ?? 0) != 0
        }

        var hasPorts: Bool {
            !(session?.listeningPorts.isEmpty ?? true)
        }
    }

    private var allCards: [ExposeCardItem] {
        var list: [ExposeCardItem] = []
        for ws in appState.workspaces {
            for tab in ws.tabs {
                let paneIds = tab.layout.allPaneIds
                for (idx, pid) in paneIds.enumerated() {
                    guard let cfg = tab.layout.findPane(pid) else { continue }
                    let session = appState.sessions[pid]
                    let isFocused = (ws.id == appState.activeWorkspaceId && tab.tabId == ws.activeTabId && pid == appState.focusedPaneId)
                    let lines = session?.buffer.tailPreviewLines(maxLines: 5) ?? []
                    list.append(
                        ExposeCardItem(
                            id: "\(ws.id)-\(tab.tabId)-\(pid)",
                            workspace: ws,
                            tab: tab,
                            paneConfig: cfg,
                            paneIndex: idx,
                            totalPanesInTab: paneIds.count,
                            session: session,
                            isFocusedCard: isFocused,
                            previewLines: lines
                        )
                    )
                }
            }
        }
        return list
    }

    private var filteredCards: [ExposeCardItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allCards.filter { card in
            switch filter {
            case .all: break
            case .running: if !card.isRunningCommand { return false }
            case .errors: if !card.hasError { return false }
            case .ports: if !card.hasPorts { return false }
            }
            if q.isEmpty { return true }
            let portHit = card.session?.listeningPorts.contains(where: { String($0).contains(q) }) ?? false
            let gitHit = card.session?.gitStatus?.branch.lowercased().contains(q) ?? false
            let previewHit = card.previewLines.contains(where: { $0.lowercased().contains(q) })
            return card.workspace.name.lowercased().contains(q)
                || card.tab.title.lowercased().contains(q)
                || card.cwdPath.lowercased().contains(q)
                || (card.session?.profile.name.lowercased().contains(q) ?? false)
                || (card.session?.foregroundProcessSummary?.lowercased().contains(q) ?? false)
                || portHit
                || gitHit
                || previewHit
        }
    }

    private var groupedWorkspaces: [(workspace: Workspace, cards: [ExposeCardItem])] {
        let cards = filteredCards
        var groups: [(workspace: Workspace, cards: [ExposeCardItem])] = []
        for ws in appState.workspaces {
            let matching = cards.filter { $0.workspace.id == ws.id }
            if !matching.isEmpty {
                groups.append((workspace: ws, cards: matching))
            }
        }
        return groups
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Header + Search + Filters
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 14))
                        .foregroundColor(CosmosUI.accent)
                    Text("Workspace Exposé")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundColor(CosmosUI.textPrimary)
                    CosmosShellBadge("\(appState.workspaces.count) workspaces · \(allCards.count) panes", monospaced: false)
                    Spacer()
                    CosmosShellBadge("⌘⇧O")
                    CosmosIconButton(systemImage: "xmark", help: "Close (Esc)", size: 11, boxSize: 24) {
                        dismiss()
                    }
                }

                HStack(spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11.5))
                            .foregroundColor(CosmosUI.textMuted)
                        TextField("Filter by workspace, folder, command, Git branch, port, or output...", text: $query)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12.5))
                            .foregroundColor(CosmosUI.textPrimary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7).fill(CosmosUI.bgRoot))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(CosmosUI.border, lineWidth: 1))

                    HStack(spacing: 4) {
                        ForEach(FilterMode.allCases) { mode in
                            Button {
                                filter = mode
                            } label: {
                                Text(mode.rawValue)
                                    .font(.system(size: 11, weight: filter == mode ? .semibold : .regular))
                                    .foregroundColor(filter == mode ? CosmosUI.textPrimary : CosmosUI.textSecondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6)
                                            .fill(filter == mode ? CosmosUI.accent.opacity(0.22) : CosmosUI.bgRoot)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(filter == mode ? CosmosUI.accent.opacity(0.6) : CosmosUI.border, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(14)
            .background(CosmosUI.bgElevated)
            .overlay(alignment: .bottom) {
                Rectangle().fill(CosmosUI.border).frame(height: 1)
            }

            if groupedWorkspaces.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 26))
                        .foregroundColor(CosmosUI.textMuted)
                    Text("No matching terminal panes")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(CosmosUI.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(groupedWorkspaces, id: \.workspace.id) { group in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 7) {
                                    Circle()
                                        .fill(Color(hexString: group.workspace.colorHex) ?? CosmosUI.accent)
                                        .frame(width: 8, height: 8)
                                    Text(group.workspace.name)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundColor(CosmosUI.textPrimary)
                                    CosmosShellBadge("\(group.cards.count) pane(s)", monospaced: false)
                                }

                                LazyVGrid(
                                    columns: [GridItem(.adaptive(minimum: 270, maximum: 380), spacing: 10)],
                                    spacing: 10
                                ) {
                                    ForEach(group.cards) { card in
                                        ExposePaneCard(card: card, appState: appState) {
                                            appState.focusPaneLocation(
                                                workspaceId: card.workspace.id,
                                                tabId: card.tab.tabId,
                                                paneId: card.paneConfig.paneId
                                            )
                                            dismiss()
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            }
        }
        .frame(width: 920, height: 600)
        .background(CosmosUI.bgSurface)
        .preferredColorScheme(.dark)
    }

    private struct ExposePaneCard: View {
        let card: ExposeCardItem
        @ObservedObject var appState: AppState
        let onSelect: () -> Void

        @State private var hovered = false

        private var theme: TerminalThemePreset {
            TerminalThemePreset.preset(for: card.paneConfig.themeId ?? appState.settings.themeId)
        }

        private var activityKind: TabActivityKind {
            card.session?.activityKind ?? .idle
        }

        var body: some View {
            Button(action: onSelect) {
                VStack(alignment: .leading, spacing: 0) {
                    // Card Header
                    HStack(spacing: 6) {
                        TabActivityIconView(
                            kind: activityKind,
                            accentColor: theme.accent.swiftUIColor,
                            activityLevel: card.session?.activityLevel ?? 0
                        )

                        Text(card.tab.customTitle ? card.tab.title : card.cwdLeaf)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(CosmosUI.textPrimary)
                            .lineLimit(1)

                        if card.totalPanesInTab > 1 {
                            CosmosShellBadge("Pane \(card.paneIndex + 1)/\(card.totalPanesInTab)", monospaced: false)
                        }

                        Spacer()

                        if let session = card.session {
                            if session.commandRunning {
                                CosmosShellBadge("running…", color: CosmosUI.accent, monospaced: false)
                            } else if let code = session.lastCommandExitCode {
                                CosmosShellBadge(
                                    code == 0 ? "✓" : "exit \(code)",
                                    color: code == 0 ? CosmosUI.success : CosmosUI.danger
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(CosmosUI.bgElevated)
                    .overlay(alignment: .bottom) {
                        if let progress = card.session?.progress, progress.kind != .hidden {
                            CosmosOscProgressBar(
                                progress: progress,
                                accentColor: theme.accent.swiftUIColor,
                                height: 2.0
                            )
                        }
                    }

                    // Live terminal preview snippet
                    VStack(alignment: .leading, spacing: 2) {
                        if card.previewLines.isEmpty {
                            Text(card.session == nil ? "Session sleeping (click to activate)" : "Shell ready")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundColor(theme.foreground.swiftUIColor.opacity(0.45))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            ForEach(Array(card.previewLines.enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundColor(theme.foreground.swiftUIColor.opacity(0.88))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding(8)
                    .frame(height: 82, alignment: .topLeading)
                    .background(theme.background.swiftUIColor)

                    // Metadata footer
                    HStack(spacing: 5) {
                        CosmosShellBadge(card.session?.profile.shell.badge ?? "SH")
                        if let git = card.session?.gitStatus {
                            CosmosShellBadge(
                                "⌥ \(git.badgeText)",
                                color: git.isDirty ? CosmosUI.warning : CosmosUI.success,
                                maxWidth: 110
                            )
                        }
                        if let ports = card.session?.listeningPorts, !ports.isEmpty {
                            ForEach(ports.prefix(2), id: \.self) { port in
                                CosmosShellBadge(":\(port)", color: CosmosUI.success)
                            }
                        }
                        Spacer()
                        Text(card.cwdPath)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundColor(CosmosUI.textMuted)
                            .lineLimit(1)
                            .truncationMode(.head)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(CosmosUI.bgElevated.opacity(0.7))
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(
                            card.isFocusedCard
                                ? CosmosUI.accent
                                : (hovered ? CosmosUI.borderStrong : CosmosUI.border),
                            lineWidth: card.isFocusedCard ? 1.5 : 1
                        )
                )
                .shadow(color: hovered ? Color.black.opacity(0.4) : Color.clear, radius: 10, y: 3)
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
        }
    }
}
