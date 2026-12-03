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
                        Rectangle()
                            .fill(Color.primary.opacity(0.14))
                            .frame(width: dividerWidth, height: geo.size.height)
                            .gesture(
                                DragGesture(coordinateSpace: .local)
                                    .onChanged { value in
                                        let newRatio = Double((firstW + value.translation.width) / usableW)
                                        appState.updateSplitRatio(splitId: splitId, ratio: newRatio)
                                    }
                            )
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
                        Rectangle()
                            .fill(Color.primary.opacity(0.14))
                            .frame(width: geo.size.width, height: dividerHeight)
                            .gesture(
                                DragGesture(coordinateSpace: .local)
                                    .onChanged { value in
                                        let newRatio = Double((firstH + value.translation.height) / usableH)
                                        appState.updateSplitRatio(splitId: splitId, ratio: newRatio)
                                    }
                            )
                        SplitTreeView(node: second, appState: appState, theme: theme)
                            .frame(width: geo.size.width, height: secondH)
                    }
                }
            }
        }
    }
}

public struct TerminalPaneView: View {
    public let config: TerminalPaneConfig
    @ObservedObject public var appState: AppState
    public let theme: TerminalThemePreset

    private var isFocused: Bool {
        appState.focusedPaneId == config.paneId
    }

    public var body: some View {
        Group {
            if let session = appState.sessions[config.paneId] {
                if let failure = session.failureReport {
                    LaunchFailureView(
                        report: failure,
                        onRecover: { mode in
                            appState.recoverPane(config.paneId, mode: mode)
                        },
                        onClose: {
                            appState.closePane(config.paneId)
                        }
                    )
                } else {
                    ZStack(alignment: .topTrailing) {
                        theme.background.swiftUIColor
                            .opacity(appState.settings.translucentWindow ? appState.settings.terminalOpacity : 1.0)

                        NativeTerminalView(
                            session: session,
                            theme: theme,
                            fontFamily: appState.settings.fontFamily,
                            fontSize: appState.settings.fontSize,
                            lineHeight: appState.settings.lineHeight,
                            copyOnSelect: appState.settings.copyOnSelect,
                            confirmMultilinePaste: appState.settings.confirmMultilinePaste,
                            optionAsMeta: appState.settings.optionAsMeta,
                            searchQuery: appState.searchQuery,
                            isFocused: isFocused,
                            onFocus: {
                                appState.focusedPaneId = config.paneId
                            }
                        )

                        if session.state == .exited {
                            HStack(spacing: 8) {
                                Text("Exited (\(session.exitCode ?? 0))")
                                    .font(.caption.bold())
                                Button("Restart") {
                                    appState.recoverPane(config.paneId, mode: .retryOriginal)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                Button("Close") {
                                    appState.closePane(config.paneId)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            .padding(8)
                            .background(.ultraThinMaterial)
                            .cornerRadius(8)
                            .padding(10)
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 2)
                            .stroke(
                                isFocused ? CosmosBrandTheme.skyAccent.opacity(0.55) : Color.clear,
                                lineWidth: 1.5
                            )
                    )
                }
            } else {
                ProgressView("Starting shell...")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

public struct LaunchFailureView: View {
    public let report: LaunchFailureReport
    public let onRecover: (RecoveryMode) -> Void
    public let onClose: () -> Void
    @State private var copied = false

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title2)
                        .foregroundColor(CosmosBrandTheme.stateError)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Shell Launch Failed — \(report.profileName)")
                            .font(.headline)
                        Text(report.stageSummary)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button("Close Pane", role: .destructive, action: onClose)
                        .buttonStyle(.bordered)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("EXECUTABLE & CONTEXT")
                        .font(.caption.bold())
                        .foregroundColor(.secondary)
                    Text("Executable: \(report.executable)")
                        .font(.system(.caption, design: .monospaced))
                    Text("Args: \(report.arguments.joined(separator: " "))")
                        .font(.system(.caption, design: .monospaced))
                    Text("Directory: \(report.cwd)")
                        .font(.system(.caption, design: .monospaced))
                    Text("Environment: \(report.envMode.label)")
                        .font(.system(.caption, design: .monospaced))
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.05))
                .cornerRadius(8)

                if !report.startupOutput.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("STARTUP OUTPUT EXCERPT")
                            .font(.caption.bold())
                            .foregroundColor(.secondary)
                        Text(report.startupOutput)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.black.opacity(0.45))
                            .cornerRadius(6)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("ACTIONABLE RECOVERY OPTIONS")
                        .font(.caption.bold())
                        .foregroundColor(.secondary)

                    ForEach(report.suggestedRecoveries) { suggestion in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(suggestion.label)
                                    .font(.subheadline.bold())
                                Text(suggestion.description)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Button("Launch") {
                                onRecover(suggestion.mode)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(8)
                        .background(Color.primary.opacity(0.04))
                        .cornerRadius(8)
                    }
                }

                HStack {
                    Button(copied ? "Copied Redacted Report!" : "Copy Redacted Diagnostic Report") {
                        let text = report.formattedRedactedReport(
                            homeDirectory: ShellDiscoveryService.currentUserInfo().homeDirectory
                        )
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                        copied = true
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                }
            }
            .padding(20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(CosmosBrandTheme.deepCharcoal.opacity(0.95))
    }
}
