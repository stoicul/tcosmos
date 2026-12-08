import AppKit
import SwiftUI

public struct SplitTreeView: View {
    public let node: LayoutNode
    @ObservedObject public var appState: AppState
    public let theme: TerminalThemePreset

    public init(node: LayoutNode, appState: AppState, theme: TerminalThemePreset) {
        self.node = node
        self.appState = appState
        self.theme = theme
    }

    public var body: some View {
        switch node {
        case .terminal(let config):
            TerminalPaneView(
                config: config,
                appState: appState,
                theme: TerminalThemePreset.preset(for: config.themeId ?? theme.id)
            )
        case .split(let splitId, let direction, let ratio, let first, let second):
            GeometryReader { geo in
                if direction == .horizontal {
                    let dividerWidth: CGFloat = 4
                    let usableW = max(120, geo.size.width - dividerWidth)
                    let firstW = usableW * CGFloat(ratio)
                    let secondW = usableW - firstW
                    HStack(spacing: 0) {
                        SplitTreeView(node: first, appState: appState, theme: theme)
                            .frame(width: firstW, height: geo.size.height)
                        SplitSash(isHorizontal: true) { delta in
                            let newRatio = Double((firstW + delta.width) / usableW)
                            appState.updateSplitRatio(splitId: splitId, ratio: newRatio)
                        }
                        .frame(width: dividerWidth, height: geo.size.height)
                        SplitTreeView(node: second, appState: appState, theme: theme)
                            .frame(width: secondW, height: geo.size.height)
                    }
                } else {
                    let dividerHeight: CGFloat = 4
                    let usableH = max(120, geo.size.height - dividerHeight)
                    let firstH = usableH * CGFloat(ratio)
                    let secondH = usableH - firstH
                    VStack(spacing: 0) {
                        SplitTreeView(node: first, appState: appState, theme: theme)
                            .frame(width: geo.size.width, height: firstH)
                        SplitSash(isHorizontal: false) { delta in
                            let newRatio = Double((firstH + delta.height) / usableH)
                            appState.updateSplitRatio(splitId: splitId, ratio: newRatio)
                        }
                        .frame(width: geo.size.width, height: dividerHeight)
                        SplitTreeView(node: second, appState: appState, theme: theme)
                            .frame(width: geo.size.width, height: secondH)
                    }
                }
            }
        }
    }
}

private struct SplitSash: View {
    let isHorizontal: Bool
    let onDrag: (CGSize) -> Void
    @State private var hovered = false
    @State private var dragging = false

    var body: some View {
        Rectangle()
            .fill((hovered || dragging) ? CosmosUI.accent : CosmosUI.border)
            .contentShape(Rectangle())
            .onHover { isHovering in
                hovered = isHovering
                if isHovering {
                    (isHorizontal ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push()
                } else {
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(coordinateSpace: .local)
                    .onChanged { value in
                        dragging = true
                        onDrag(value.translation)
                    }
                    .onEnded { _ in
                        dragging = false
                    }
            )
    }
}

public struct TerminalPaneView: View {
    public let config: TerminalPaneConfig
    @ObservedObject public var appState: AppState
    public let theme: TerminalThemePreset

    @State private var showThemePopover = false
    @State private var localSearchOpen = false
    @State private var localSearchQuery = ""
    @State private var searchStep = 0

    private var isFocused: Bool {
        appState.focusedPaneId == config.paneId
    }

    private var effectiveSearchQuery: String {
        if localSearchOpen && !localSearchQuery.isEmpty {
            return localSearchQuery
        }
        return appState.showSearchBar ? appState.searchQuery : ""
    }

    public var body: some View {
        Group {
            if let session = appState.sessions[config.paneId] {
                TerminalPaneContentView(
                    config: config,
                    session: session,
                    appState: appState,
                    theme: theme,
                    isFocused: isFocused,
                    effectiveSearchQuery: effectiveSearchQuery,
                    searchStep: searchStep,
                    showThemePopover: $showThemePopover,
                    localSearchOpen: $localSearchOpen,
                    localSearchQuery: $localSearchQuery,
                    onSearchStep: { delta in
                        searchStep += delta
                    }
                )
            } else {
                ProgressView("Starting shell...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(CosmosUI.bgRoot.opacity(0.6))
            }
        }
    }
}

private struct TerminalPaneContentView: View {
    let config: TerminalPaneConfig
    @ObservedObject var session: LiveTerminalSession
    @ObservedObject var appState: AppState
    let theme: TerminalThemePreset
    let isFocused: Bool
    let effectiveSearchQuery: String
    let searchStep: Int

    @Binding var showThemePopover: Bool
    @Binding var localSearchOpen: Bool
    @Binding var localSearchQuery: String
    let onSearchStep: (Int) -> Void

    @State private var hoveredBlock: TerminalCommandBlock?
    @State private var hoveredBlockTopY: CGFloat = 0
    @State private var stickyBlock: TerminalCommandBlock?
    @State private var hoveredLink: DetectedTerminalLink?
    @State private var copiedBlockFeedback: Bool = false

    private var cwdLeafName: String {
        let trimmed = session.cwd.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if trimmed.isEmpty { return "/" }
        return URL(fileURLWithPath: session.cwd.path).lastPathComponent
    }

    var body: some View {
        VStack(spacing: 0) {
            // 28px Pane Header matching Windows TerminalPane.tsx
            PaneHeaderView(
                config: config,
                session: session,
                appState: appState,
                theme: theme,
                cwdLeafName: cwdLeafName,
                showThemePopover: $showThemePopover,
                localSearchOpen: $localSearchOpen
            )

            Rectangle()
                .fill(CosmosUI.border)
                .frame(height: 1)

            if let failure = session.failureReport {
                LaunchFailureView(
                    report: failure,
                    onRecover: { mode in
                        appState.recoverPane(config.paneId, mode: mode)
                    },
                    onOpenEnvInspector: {
                        appState.activeSheet = .environmentInspector(initialMode: failure.envMode, initialTab: .variables)
                    },
                    onEditProfile: {
                        appState.activeSheet = .profileEditor(session.profile)
                    },
                    onClose: {
                        appState.closePane(config.paneId, skipConfirmation: true)
                    }
                )
            } else {
                ZStack(alignment: .topTrailing) {
                    theme.background.swiftUIColor
                        .opacity(appState.settings.isTerminalTranslucent ? appState.settings.terminalOpacity : 1.0)

                    let profileGlowColor = Color(hexString: session.profile.resolvedAccentHex) ?? theme.accent.swiftUIColor
                    LinearGradient(
                        colors: [profileGlowColor.opacity(0.11), Color.clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 46)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(profileGlowColor.opacity(0.32))
                            .frame(height: 1)
                    }
                    .allowsHitTesting(false)

                    NativeTerminalView(
                        session: session,
                        paneId: config.paneId,
                        theme: theme,
                        textColorOverride: Color(hexString: config.textColorHex).map { NSColor($0) },
                        fontFamily: appState.settings.fontFamily,
                        fontSize: appState.settings.fontSize,
                        lineHeight: appState.settings.lineHeight,
                        cursorStyle: appState.settings.cursorStyle,
                        cursorBlink: appState.settings.cursorBlink,
                        copyOnSelect: appState.settings.copyOnSelect,
                        confirmMultilinePaste: appState.settings.confirmMultilinePaste,
                        optionAsMeta: appState.settings.optionAsMeta,
                        searchQuery: effectiveSearchQuery,
                        searchStep: searchStep,
                        promptJumpRequest: appState.promptJumpRequest,
                        isFocused: isFocused,
                        onFocus: {
                            appState.focusedPaneId = config.paneId
                        },
                        onRequestMultilinePaste: { text in
                            appState.requestMultilinePaste(paneId: config.paneId, text: text)
                        },
                        onRequestFind: {
                            localSearchOpen = true
                        },
                        onSplitRight: {
                            appState.splitPane(config.paneId, direction: .horizontal)
                        },
                        onSplitDown: {
                            appState.splitPane(config.paneId, direction: .vertical)
                        },
                        onAdjustFontSize: { delta in
                            appState.adjustFontSize(delta: delta)
                        },
                        onResetFontSize: {
                            appState.resetFontSize()
                        },
                        onHoveredBlockChanged: { block, topY in
                            hoveredBlock = block
                            hoveredBlockTopY = topY
                        },
                        onStickyBlockChanged: { block in
                            stickyBlock = block
                        },
                        onHoveredLinkChanged: { link in
                            hoveredLink = link
                        },
                        onSendInputData: { data in
                            appState.sendInputData(data, fromPaneId: config.paneId)
                        }
                    )

                    if appState.settings.ambientEffect != .none {
                        AmbientEffectOverlay(
                            effect: appState.settings.ambientEffect,
                            intensity: appState.settings.ambientEffectIntensity,
                            activityLevel: session.activityLevel,
                            isCommandRunning: session.commandRunning
                        )
                    }

                    if let sticky = stickyBlock, !localSearchOpen {
                        StickyCommandHeaderBar(
                            block: sticky,
                            accentColor: theme.accent.swiftUIColor,
                            onCopyOutput: {
                                let out = session.buffer.commandBlockOutputText(sticky)
                                if !out.isEmpty {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(out, forType: .string)
                                }
                            },
                            onJumpToPrompt: {
                                appState.jumpPrompt(direction: 0, paneId: config.paneId, targetRow: sticky.promptRow)
                            }
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if let block = hoveredBlock, block.hasExecuted, !localSearchOpen, session.state != .exited {
                        let yOffset = max(stickyBlock != nil ? 30 : 6, hoveredBlockTopY)
                        HStack(spacing: 4) {
                            if let cmd = block.commandText, !cmd.isEmpty {
                                Button {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(cmd, forType: .string)
                                    copiedBlockFeedback = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                                        copiedBlockFeedback = false
                                    }
                                } label: {
                                    Label(copiedBlockFeedback ? "Copied" : "Cmd", systemImage: copiedBlockFeedback ? "checkmark" : "doc.on.doc")
                                        .font(.system(size: 10, weight: .medium))
                                }
                                .buttonStyle(CosmosSecondaryButtonStyle())
                                .cosmosTooltip("Copy command: \(cmd)")
                            }

                            Button {
                                let out = session.buffer.commandBlockOutputText(block)
                                if !out.isEmpty {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(out, forType: .string)
                                }
                            } label: {
                                Label("Output", systemImage: "text.alignleft")
                                    .font(.system(size: 10, weight: .medium))
                            }
                            .buttonStyle(CosmosSecondaryButtonStyle())
                            .cosmosTooltip("Copy block output")

                            if let cmd = block.commandText, !cmd.isEmpty, session.state == .running {
                                Button {
                                    session.rerunCommand(cmd)
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 10, weight: .semibold))
                                }
                                .buttonStyle(CosmosSecondaryButtonStyle())
                                .cosmosTooltip("Rerun: \(cmd)")
                            }
                        }
                        .padding(3)
                        .background(RoundedRectangle(cornerRadius: 6).fill(CosmosUI.bgElevated.opacity(0.92)))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(CosmosUI.borderStrong, lineWidth: 1))
                        .shadow(color: Color.black.opacity(0.35), radius: 6, y: 2)
                        .padding(.trailing, 14)
                        .padding(.top, yOffset)
                    }

                    if let link = hoveredLink, !localSearchOpen {
                        VStack {
                            Spacer()
                            HStack {
                                HStack(spacing: 5) {
                                    Image(systemName: {
                                        if case .filePath = link.kind { return "doc.text" }
                                        return "link"
                                    }())
                                    .font(.system(size: 10))
                                    .foregroundColor(CosmosUI.accent)
                                    Text("⌘+Click: \(link.displayText)")
                                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                        .foregroundColor(CosmosUI.textPrimary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 5).fill(CosmosUI.bgElevated.opacity(0.92)))
                                .overlay(RoundedRectangle(cornerRadius: 5).stroke(CosmosUI.borderStrong, lineWidth: 1))
                                .padding(.leading, 14)
                                .padding(.bottom, 8)
                                Spacer()
                            }
                        }
                        .allowsHitTesting(false)
                    }

                    if localSearchOpen {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 11))
                                .foregroundColor(CosmosUI.textSecondary)
                            TextField("Find in scrollback...", text: $localSearchQuery)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12))
                                .foregroundColor(CosmosUI.textPrimary)
                                .frame(width: 180)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 4).fill(CosmosUI.bgRoot))
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(CosmosUI.border, lineWidth: 1))
                                .onSubmit {
                                    onSearchStep(1)
                                }
                            Button("Prev") { onSearchStep(-1) }
                                .buttonStyle(CosmosSecondaryButtonStyle())
                            Button("Next") { onSearchStep(1) }
                                .buttonStyle(CosmosSecondaryButtonStyle())
                            CosmosIconButton(systemImage: "xmark", help: "Close Find", size: 10, boxSize: 22) {
                                localSearchOpen = false
                                localSearchQuery = ""
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8).fill(CosmosUI.bgElevated))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CosmosUI.borderStrong, lineWidth: 1))
                        .shadow(color: Color.black.opacity(0.45), radius: 12, y: 4)
                        .padding(10)
                    } else if session.state == .exited {
                        HStack(spacing: 8) {
                            Text("Exited (\(session.exitCode ?? 0))")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(CosmosUI.textPrimary)
                            Button("Restart") {
                                appState.restartPane(config.paneId)
                            }
                            .buttonStyle(CosmosPrimaryButtonStyle())
                            Button("Close") {
                                appState.closePane(config.paneId, skipConfirmation: true)
                            }
                            .buttonStyle(CosmosSecondaryButtonStyle())
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(CosmosUI.bgElevated.opacity(0.95)))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CosmosUI.borderStrong, lineWidth: 1))
                        .shadow(color: Color.black.opacity(0.4), radius: 10, y: 4)
                        .padding(10)
                    }
                }
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 2)
                .stroke(
                    appState.isPaneBroadcasting(config.paneId)
                        ? CosmosUI.warning.opacity(0.9)
                        : (isFocused ? CosmosUI.accent.opacity(0.45) : CosmosUI.border.opacity(0.6)),
                    lineWidth: appState.isPaneBroadcasting(config.paneId) ? 2 : 1
                )
                .shadow(
                    color: appState.isPaneBroadcasting(config.paneId) ? CosmosUI.warning.opacity(0.42) : Color.clear,
                    radius: appState.isPaneBroadcasting(config.paneId) ? 6 : 0
                )
        )
        .onTapGesture {
            appState.focusedPaneId = config.paneId
        }
    }
}

private struct StickyCommandHeaderBar: View {
    let block: TerminalCommandBlock
    let accentColor: Color
    let onCopyOutput: () -> Void
    let onJumpToPrompt: () -> Void

    private var statusColor: Color {
        if block.isRunning { return accentColor }
        if let code = block.exitCode {
            return code == 0 ? CosmosUI.success : CosmosUI.danger
        }
        return CosmosUI.textSecondary
    }

    private var statusLabel: String {
        if block.isRunning { return "running…" }
        if let code = block.exitCode {
            return code == 0 ? "✓" : "exit \(code)"
        }
        return ""
    }

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(statusColor)
                .frame(width: 6, height: 6)

            Text(block.commandText ?? "Command Block")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundColor(CosmosUI.textPrimary)
                .lineLimit(1)

            if !statusLabel.isEmpty {
                CosmosShellBadge(statusLabel, color: statusColor)
            }

            Spacer()

            Button("Copy Output", action: onCopyOutput)
                .buttonStyle(CosmosSecondaryButtonStyle())

            Button {
                onJumpToPrompt()
            } label: {
                Label("Prompt", systemImage: "arrow.up")
                    .font(.system(size: 10.5, weight: .medium))
            }
            .buttonStyle(CosmosSecondaryButtonStyle())
        }
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(CosmosUI.bgElevated.opacity(0.92))
        .overlay(alignment: .bottom) {
            Rectangle().fill(CosmosUI.border).frame(height: 1)
        }
    }
}

private struct PaneHeaderView: View {
    let config: TerminalPaneConfig
    @ObservedObject var session: LiveTerminalSession
    @ObservedObject var appState: AppState
    let theme: TerminalThemePreset
    let cwdLeafName: String

    @Binding var showThemePopover: Bool
    @Binding var localSearchOpen: Bool

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 6) {
                if appState.settings.showTabActivityIndicators && session.activityKind != .idle {
                    TabActivityIconView(
                        kind: session.activityKind,
                        accentColor: theme.accent.swiftUIColor,
                        activityLevel: session.activityLevel
                    )
                    .cosmosTooltip(session.foregroundProcessSummary.map { "\(session.activityKind.label): \($0)" } ?? session.activityKind.label)
                } else {
                    Circle()
                        .fill(theme.accent.swiftUIColor)
                        .frame(width: 7, height: 7)
                        .cosmosTooltip("Idle terminal pane")
                }

                CosmosShellBadge(session.profile.shell.badge)

                Text(session.title.isEmpty ? (config.title ?? session.profile.name) : session.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(CosmosUI.textPrimary)
                    .lineLimit(1)

                CosmosStatePill(state: session.state)

                CosmosShellBadge(cwdLeafName, maxWidth: 145)
                    .cosmosTooltip("Current folder: \(session.cwd.path) (\(session.cwd.source.rawValue))")

                if let git = session.gitStatus {
                    CosmosShellBadge(
                        "⌥ \(git.badgeText)",
                        color: git.isDirty ? CosmosUI.warning : CosmosUI.success,
                        maxWidth: 155
                    )
                    .cosmosTooltip(
                        "Git branch: \(git.branch)"
                            + (git.isDirty ? " • \(git.dirtyCount) uncommitted change(s)" : " • clean")
                            + (git.ahead > 0 ? " • ↑\(git.ahead)" : "")
                            + (git.behind > 0 ? " • ↓\(git.behind)" : "")
                    )
                }

                if !session.listeningPorts.isEmpty {
                    ForEach(session.listeningPorts.prefix(3), id: \.self) { port in
                        Button {
                            if let url = URL(string: "http://localhost:\(port)") {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(CosmosUI.success)
                                    .frame(width: 5, height: 5)
                                Text(":\(port)")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundColor(CosmosUI.success)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                Capsule()
                                    .fill(CosmosUI.success.opacity(0.14))
                            )
                            .overlay(
                                Capsule()
                                    .stroke(CosmosUI.success.opacity(0.35), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .cosmosTooltip("Listening TCP port \(port) — click to open http://localhost:\(port)")
                    }
                    if session.listeningPorts.count > 3 {
                        CosmosShellBadge("+\(session.listeningPorts.count - 3)", color: CosmosUI.success)
                    }
                }

                if appState.isPaneBroadcasting(config.paneId) {
                    CosmosShellBadge("SYNC", color: CosmosUI.warning)
                        .cosmosTooltip("Broadcast input active across \(appState.activeBroadcastPaneIds.count) panes (⌘⇧B)")
                }

                if session.commandRunning {
                    CosmosShellBadge("running…", color: CosmosUI.accent, monospaced: false)
                        .cosmosTooltip("Command currently executing (OSC 133)")
                } else if let exitCode = session.lastCommandExitCode {
                    let durationSuffix = (session.lastCommandDurationMs ?? 0) >= 1000
                        ? String(format: " %.1fs", Double(session.lastCommandDurationMs ?? 0) / 1000.0)
                        : ""
                    let badgeLabel = (exitCode == 0 ? "✓" : "exit \(exitCode)") + durationSuffix
                    CosmosShellBadge(
                        badgeLabel,
                        color: exitCode == 0 ? CosmosUI.success : CosmosUI.danger
                    )
                    .cosmosTooltip("Last command exit code: \(exitCode)")
                }

                if let progress = session.progress, progress.kind != .hidden {
                    let badgeColor: Color = {
                        switch progress.kind {
                        case .error: return CosmosUI.danger
                        case .paused: return CosmosUI.warning
                        default: return theme.accent.swiftUIColor
                        }
                    }()
                    let label: String = {
                        switch progress.kind {
                        case .indeterminate: return "working…"
                        case .paused: return "paused \(progress.percent ?? 0)%"
                        case .error: return "err \(progress.percent ?? 100)%"
                        case .normal: return "\(progress.percent ?? 0)%"
                        case .hidden: return ""
                        }
                    }()
                    CosmosShellBadge(label, color: badgeColor)
                        .cosmosTooltip("Terminal progress (OSC 9;4): \(label)")
                }

                CosmosShellBadge(theme.shortLabel, monospaced: false)
                    .cosmosTooltip("Active color profile for this terminal")

                if session.plan.envMode != .inherit {
                    CosmosShellBadge("env:\(session.plan.envMode.rawValue)", color: CosmosUI.warning)
                        .cosmosTooltip("Environment mode: \(session.plan.envMode.label)")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 2) {
                CosmosIconButton(
                    systemImage: "paintpalette",
                    help: "Change Color Profile & Text Color for this terminal",
                    size: 11.5,
                    boxSize: 22,
                    tint: Color(hexString: config.textColorHex) ?? CosmosUI.textSecondary,
                    active: showThemePopover
                ) {
                    showThemePopover.toggle()
                }
                .popover(isPresented: $showThemePopover, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("TERMINAL TEXT COLOR")
                                .font(.system(size: 10, weight: .semibold))
                                .tracking(0.6)
                                .foregroundColor(CosmosUI.textMuted)
                            Spacer()
                            CosmosIconButton(systemImage: "xmark", help: "Close", size: 9.5, boxSize: 18) {
                                showThemePopover = false
                            }
                        }

                        PaneTextColorPicker(
                            selectedHex: config.textColorHex,
                            themeDefaultColor: theme.foreground.swiftUIColor
                        ) { newHex in
                            appState.setPaneTextColor(config.paneId, hex: newHex)
                        }

                        Rectangle()
                            .fill(CosmosUI.border)
                            .frame(height: 1)

                        Text("PANE COLOR PROFILE")
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.6)
                            .foregroundColor(CosmosUI.textMuted)

                        ScrollView {
                            ThemeSwatchGridPicker(
                                selectedThemeId: config.themeId,
                                includeAppDefaultOption: true,
                                compact: true,
                                columnsCount: 2
                            ) { newThemeId in
                                appState.setPaneTheme(config.paneId, themeId: newThemeId)
                                showThemePopover = false
                            }
                        }
                        .frame(maxHeight: 260)
                    }
                    .padding(10)
                    .frame(width: 320)
                    .background(CosmosUI.bgSurface)
                    .preferredColorScheme(.dark)
                }

                CosmosIconButton(
                    systemImage: "magnifyingglass",
                    help: "Find in Pane",
                    size: 11,
                    boxSize: 22,
                    active: localSearchOpen
                ) {
                    localSearchOpen.toggle()
                }

                CosmosIconButton(
                    systemImage: "rectangle.split.2x1",
                    help: "Split Right",
                    size: 11,
                    boxSize: 22
                ) {
                    appState.splitPane(config.paneId, direction: .horizontal)
                }

                CosmosIconButton(
                    systemImage: "rectangle.split.1x2",
                    help: "Split Down",
                    size: 11,
                    boxSize: 22
                ) {
                    appState.splitPane(config.paneId, direction: .vertical)
                }

                if (appState.activeTab?.layout.allPaneIds.count ?? 0) > 1 {
                    let syncing = appState.isPaneBroadcasting(config.paneId)
                    CosmosIconButton(
                        systemImage: "dot.radiowaves.left.and.right",
                        help: syncing ? "Remove Pane from Broadcast Input (Cmd+Shift+B)" : "Broadcast Input Across Panes (Cmd+Shift+B)",
                        size: 11,
                        boxSize: 22,
                        tint: syncing ? CosmosUI.warning : CosmosUI.textSecondary,
                        active: syncing
                    ) {
                        appState.togglePaneBroadcast(config.paneId)
                    }

                    let zoomed = appState.isPaneZoomed(config.paneId)
                    CosmosIconButton(
                        systemImage: zoomed ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                        help: zoomed ? "Restore Split Panes (Cmd+Shift+Return)" : "Zoom Pane (Cmd+Shift+Return)",
                        size: 10.5,
                        boxSize: 22,
                        tint: zoomed ? CosmosUI.accent : CosmosUI.textSecondary,
                        active: zoomed
                    ) {
                        appState.togglePaneZoom(config.paneId)
                    }
                }

                if session.state == .exited || session.state == .failed {
                    CosmosIconButton(
                        systemImage: "arrow.clockwise",
                        help: "Restart Shell in Current Folder",
                        size: 11,
                        boxSize: 22,
                        tint: CosmosUI.accent
                    ) {
                        appState.restartPane(config.paneId)
                    }
                }

                CosmosIconButton(
                    systemImage: "xmark",
                    help: "Close Pane",
                    size: 10,
                    boxSize: 22
                ) {
                    appState.closePane(config.paneId)
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(
            CosmosUI.chromeElevated(
                translucent: appState.settings.translucentChrome,
                opacity: appState.settings.terminalOpacity
            )
        )
        .overlay(alignment: .bottom) {
            if let progress = session.progress, progress.kind != .hidden {
                CosmosOscProgressBar(
                    progress: progress,
                    accentColor: theme.accent.swiftUIColor,
                    height: 2.5
                )
            }
        }
    }
}

private struct PaneTextColorPicker: View {
    let selectedHex: String?
    let themeDefaultColor: Color
    let onSelect: (String?) -> Void

    private static let presets: [(label: String, hex: String)] = [
        ("Ice", "#E5EDF7"),
        ("White", "#FFFFFF"),
        ("Phosphor Green", "#4ADE80"),
        ("Sky Blue", "#38BDF8"),
        ("Amber", "#FBBF24"),
        ("Coral", "#FB923C"),
        ("Rose", "#F472B6"),
        ("Violet", "#A78BFA"),
        ("Slate", "#94A3B8"),
    ]

    var body: some View {
        HStack(spacing: 6) {
            Button {
                onSelect(nil)
            } label: {
                Text("Default")
                    .font(.system(size: 10.5, weight: selectedHex == nil ? .semibold : .medium))
                    .foregroundColor(selectedHex == nil ? CosmosUI.textPrimary : CosmosUI.textSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5)
                            .fill(selectedHex == nil ? CosmosUI.bgActive : CosmosUI.bgRoot)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(selectedHex == nil ? CosmosUI.accent : CosmosUI.borderStrong, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .cosmosTooltip("Use the theme's default text color")

            ForEach(Self.presets, id: \.hex) { preset in
                let isSelected = selectedHex?.caseInsensitiveCompare(preset.hex) == .orderedSame
                Button {
                    onSelect(preset.hex)
                } label: {
                    Circle()
                        .fill(Color(hexString: preset.hex) ?? CosmosUI.textPrimary)
                        .frame(width: 14, height: 14)
                        .overlay(
                            Circle()
                                .stroke(isSelected ? Color.white : CosmosUI.borderStrong, lineWidth: isSelected ? 2 : 1)
                        )
                        .scaleEffect(isSelected ? 1.12 : 1.0)
                }
                .buttonStyle(.plain)
                .cosmosTooltip("\(preset.label) (\(preset.hex))")
            }

            Spacer(minLength: 2)

            ColorPicker(
                "",
                selection: Binding(
                    get: { Color(hexString: selectedHex) ?? themeDefaultColor },
                    set: { newColor in
                        if let hex = newColor.hexString {
                            onSelect(hex)
                        }
                    }
                ),
                supportsOpacity: false
            )
            .labelsHidden()
            .frame(width: 24, height: 20)
            .cosmosTooltip("Pick custom text color")
        }
    }
}

public struct LaunchFailureView: View {
    public let report: LaunchFailureReport
    public let onRecover: (RecoveryMode) -> Void
    public let onOpenEnvInspector: () -> Void
    public let onEditProfile: () -> Void
    public let onClose: () -> Void
    @State private var copied = false

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 20))
                        .foregroundColor(CosmosUI.danger)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Shell Launch Failed — \(report.profileName)")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(CosmosUI.danger)
                        Text(report.stageSummary)
                            .font(.system(size: 12))
                            .foregroundColor(CosmosUI.textSecondary)
                    }
                    Spacer()
                    Button("Close Pane", action: onClose)
                        .buttonStyle(CosmosDangerButtonStyle())
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("EXECUTABLE & CONTEXT")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.6)
                        .foregroundColor(CosmosUI.textMuted)
                    KeyValueRow(label: "Executable", value: report.executable)
                    KeyValueRow(label: "Arguments", value: report.arguments.joined(separator: " "))
                    KeyValueRow(label: "Directory", value: report.cwd)
                    KeyValueRow(label: "Environment", value: report.envMode.label)
                    KeyValueRow(label: "Stage", value: report.stage.rawValue)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(CosmosUI.bgRoot))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(CosmosUI.border, lineWidth: 1))

                if !report.startupOutput.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("STARTUP OUTPUT EXCERPT")
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(0.6)
                            .foregroundColor(CosmosUI.textMuted)
                        Text(report.startupOutput)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundColor(Color(hex: 0xFCA5A5))
                            .textSelection(.enabled)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 6).fill(CosmosUI.bgRoot))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(CosmosUI.border, lineWidth: 1))
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("ACTIONABLE RECOVERY OPTIONS")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.6)
                        .foregroundColor(CosmosUI.textMuted)

                    ForEach(report.suggestedRecoveries) { suggestion in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(suggestion.label)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(CosmosUI.textPrimary)
                                Text(suggestion.description)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(CosmosUI.textSecondary)
                            }
                            Spacer()
                            Button("Launch") {
                                onRecover(suggestion.mode)
                            }
                            .buttonStyle(CosmosPrimaryButtonStyle())
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 8).fill(CosmosUI.bgElevated))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CosmosUI.border, lineWidth: 1))
                    }
                }

                HStack(spacing: 8) {
                    Button("Compare Environment", action: onOpenEnvInspector)
                        .buttonStyle(CosmosSecondaryButtonStyle())
                    Button("Edit Profile", action: onEditProfile)
                        .buttonStyle(CosmosSecondaryButtonStyle())
                    Button(copied ? "Copied Redacted Report!" : "Copy Redacted Report") {
                        let text = report.formattedRedactedReport(
                            homeDirectory: ShellDiscoveryService.currentUserInfo().homeDirectory
                        )
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                        copied = true
                    }
                    .buttonStyle(CosmosSecondaryButtonStyle())
                    Spacer()
                }
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 10).fill(CosmosUI.bgSurface))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(CosmosUI.danger.opacity(0.35), lineWidth: 1))
            .frame(maxWidth: 820)
            .padding(20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(
                colors: [CosmosUI.danger.opacity(0.08), CosmosUI.bgRoot],
                startPoint: .top,
                endPoint: .center
            )
        )
    }
}

private struct KeyValueRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundColor(CosmosUI.textMuted)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundColor(CosmosUI.textPrimary)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
}
