import AppKit
import SwiftUI

public struct AppLogoView: View {
    public var size: CGFloat = 24

    public var body: some View {
        Canvas { ctx, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            let center = CGPoint(x: w / 2, y: h / 2)

            // Orbital ring
            var ring = Path()
            ring.addEllipse(in: CGRect(x: -w * 0.45, y: -h * 0.18, width: w * 0.90, height: h * 0.36))
            let ringTransform = CGAffineTransform(translationX: center.x, y: center.y)
                .rotated(by: -32 * .pi / 180)
            ctx.stroke(
                ring.applying(ringTransform),
                with: .color(CosmosBrandTheme.skyAccent),
                lineWidth: max(1.2, size * 0.06)
            )

            // Core circle
            let coreRect = CGRect(x: center.x - w * 0.28, y: center.y - h * 0.28, width: w * 0.56, height: h * 0.56)
            ctx.fill(Path(ellipseIn: coreRect), with: .color(CosmosBrandTheme.deepCharcoal))
            ctx.stroke(Path(ellipseIn: coreRect), with: .color(CosmosBrandTheme.royalBlue), lineWidth: max(1.4, size * 0.08))

            // 3 status dots
            let dotR = max(1.3, size * 0.065)
            let spacing = size * 0.13
            let colors: [Color] = [
                CosmosBrandTheme.stateRunning,
                CosmosBrandTheme.stateWarning,
                CosmosBrandTheme.stateInfo,
            ]
            for (idx, color) in colors.enumerated() {
                let dx = CGFloat(idx - 1) * spacing
                let r = CGRect(x: center.x + dx - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2)
                ctx.fill(Path(ellipseIn: r), with: .color(color))
            }
        }
        .frame(width: size, height: size)
    }
}

public struct DoctorSheetView: View {
    @ObservedObject public var appState: AppState
    @Environment(\.dismiss) private var dismiss

    public var body: some View {
        let report = appState.buildDoctorReport()
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "stethoscope")
                    .foregroundColor(CosmosBrandTheme.skyAccent)
                Text("System Doctor (Read-Only)")
                    .font(.title3.bold())
                Spacer()
                Button("Close") { dismiss() }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    GroupBox("Host Capabilities") {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("OS: \(report.osVersion)")
                            Text("Architecture: \(report.architecture)")
                            Text("POSIX PTY (openpty + TIOCSCTTY): \(report.ptySupported ? "Supported" : "Unavailable")")
                            Text("Live CWD Inspection (libproc): \(report.procCwdSupported ? "Supported" : "Unavailable")")
                        }
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                    }

                    GroupBox("Discovered Shells") {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(report.profiles) { p in
                                HStack {
                                    Circle()
                                        .fill(p.available ? CosmosBrandTheme.stateRunning : CosmosBrandTheme.stateError)
                                        .frame(width: 8, height: 8)
                                    Text(p.name)
                                        .font(.caption.bold())
                                    Spacer()
                                    Text(p.executable ?? "-")
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .padding(6)
                    }

                    GroupBox("Recent Diagnostic Events") {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(report.recentEvents.prefix(15)) { evt in
                                HStack(alignment: .top) {
                                    Text("[\(evt.level.rawValue.uppercased())]")
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundColor(evt.level == .error ? CosmosBrandTheme.stateError : .secondary)
                                    Text("\(evt.category): \(evt.message)")
                                        .font(.caption)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 640, height: 520)
    }
}

public struct EnvironmentInspectorSheetView: View {
    @ObservedObject public var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var selectedMode: EnvironmentBaseMode = .inherit
    @State private var compareAgainst: EnvironmentBaseMode = .fresh
    @State private var revealNonSensitiveValues: Bool = false
    @State private var showDiff: Bool = false

    public var body: some View {
        let report = EnvironmentService.inspect(mode: selectedMode, includeValues: revealNonSensitiveValues)
        let diff = EnvironmentService.compare(baseMode: selectedMode, targetMode: compareAgainst)

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "list.bullet.rectangle")
                    .foregroundColor(CosmosBrandTheme.skyAccent)
                Text("Environment Inspector")
                    .font(.title3.bold())
                Spacer()
                Button("Close") { dismiss() }
            }

            HStack(spacing: 12) {
                Picker("Snapshot Mode", selection: $selectedMode) {
                    ForEach(EnvironmentBaseMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 260)

                Toggle("Show non-sensitive values", isOn: $revealNonSensitiveValues)
                Toggle("Compare Diff", isOn: $showDiff)
            }

            if showDiff {
                HStack {
                    Picker("Compare against", selection: $compareAgainst) {
                        ForEach(EnvironmentBaseMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .frame(width: 220)
                    Spacer()
                    Text("Added: \(diff.added.count) • Removed: \(diff.removed.count) • Changed: \(diff.changed.count) • Unchanged: \(diff.unchangedCount)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            HStack(spacing: 14) {
                Text("Variables: \(report.variableCount)")
                Text("Total Size: \(report.totalBytes) bytes")
                Text("PATH entries: \(report.pathDiagnostics.entryCount)")
                if report.pathDiagnostics.missingCount > 0 {
                    Text("Missing PATH dirs: \(report.pathDiagnostics.missingCount)")
                        .foregroundColor(CosmosBrandTheme.stateWarning)
                }
            }
            .font(.caption)

            List {
                if showDiff {
                    Section("Removed in \(compareAgainst.label)") {
                        ForEach(diff.removed) { item in
                            Text("- \(item.name) (\(item.baseBytes ?? 0) bytes)")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundColor(CosmosBrandTheme.stateError)
                        }
                    }
                    Section("Changed") {
                        ForEach(diff.changed) { item in
                            Text("~ \(item.name): \(item.baseBytes ?? 0) -> \(item.targetBytes ?? 0) bytes")
                                .font(.system(.caption, design: .monospaced))
                        }
                    }
                } else {
                    Section("Variables (Sensitive values always redacted)") {
                        ForEach(report.variables) { v in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(v.name)
                                        .font(.system(.caption, design: .monospaced).bold())
                                    Spacer()
                                    if v.isSensitive {
                                        Text("SENSITIVE")
                                            .font(.caption2)
                                            .foregroundColor(CosmosBrandTheme.stateWarning)
                                    }
                                    Text("\(v.byteCount) B")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                if let preview = v.valuePreview {
                                    Text(preview)
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundColor(.secondary)
                                        .lineLimit(2)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 720, height: 540)
    }
}

public struct ProfileEditorSheetView: View {
    @ObservedObject public var appState: AppState
    public let existingProfile: ShellProfile?
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var shell: ShellKind = .zsh
    @State private var executablePath: String = "/bin/zsh"
    @State private var argsText: String = "-l"
    @State private var defaultCwd: String = ""
    @State private var envMode: EnvironmentBaseMode = .inherit
    @State private var themeId: String = "cosmos-dark"

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(existingProfile == nil ? "New Shell Profile" : "Edit Shell Profile")
                .font(.title3.bold())

            Form {
                TextField("Profile Name", text: $name)
                Picker("Shell Kind", selection: $shell) {
                    ForEach(ShellKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                TextField("Absolute Executable Path", text: $executablePath)
                TextField("Arguments (space-separated)", text: $argsText)
                TextField("Default Directory (optional)", text: $defaultCwd)
                Picker("Environment Mode", selection: $envMode) {
                    ForEach(EnvironmentBaseMode.allCases) { m in
                        Text(m.label).tag(m)
                    }
                }
                Picker("Theme", selection: $themeId) {
                    ForEach(TerminalThemePreset.allPresets) { preset in
                        Text(preset.label).tag(preset.id)
                    }
                }
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save Profile") {
                    let args = argsText.split(separator: " ").map(String.init)
                    let profile = ShellProfile(
                        id: existingProfile?.id ?? "custom.\(UUID().uuidString.prefix(8))",
                        name: name.isEmpty ? shell.displayName : name,
                        shell: shell,
                        executablePath: executablePath,
                        args: args,
                        defaultCwd: defaultCwd.isEmpty ? nil : defaultCwd,
                        envMode: envMode,
                        themeId: themeId,
                        isBuiltin: false
                    )
                    appState.saveCustomProfile(profile)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(18)
        .frame(width: 480, height: 390)
        .onAppear {
            if let existing = existingProfile {
                name = existing.name
                shell = existing.shell
                executablePath = existing.executablePath
                argsText = existing.args.joined(separator: " ")
                defaultCwd = existing.defaultCwd ?? ""
                envMode = existing.envMode
                themeId = existing.themeId
            }
        }
    }
}

public struct SettingsSheetView: View {
    @ObservedObject public var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AppSettings = AppSettings()

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Settings & Appearance")
                    .font(.title3.bold())
                Spacer()
                Button("Done") {
                    appState.updateSettings(draft)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }

            Form {
                Section("Theme & Transparency") {
                    Picker("Color Theme", selection: $draft.themeId) {
                        ForEach(TerminalThemePreset.allPresets) { preset in
                            Text(preset.label).tag(preset.id)
                        }
                    }
                    Toggle("Translucent macOS Window Vibrancy", isOn: $draft.translucentWindow)
                    HStack {
                        Text("Terminal Opacity")
                        Slider(value: $draft.terminalOpacity, in: 0.45...1.0, step: 0.02)
                        Text("\(Int(draft.terminalOpacity * 100))%")
                            .frame(width: 42)
                    }
                }

                Section("Typography") {
                    TextField("Font Family", text: $draft.fontFamily)
                    Stepper("Font Size: \(Int(draft.fontSize)) pt", value: $draft.fontSize, in: 9...28, step: 1)
                    HStack {
                        Text("Line Height")
                        Slider(value: $draft.lineHeight, in: 1.0...1.8, step: 0.05)
                        Text(String(format: "%.2f", draft.lineHeight))
                            .frame(width: 42)
                    }
                }

                Section("Terminal & Behavior") {
                    Toggle("Option Key Acts as Meta (Esc+)", isOn: $draft.optionAsMeta)
                    Toggle("Copy on Selection", isOn: $draft.copyOnSelect)
                    Toggle("Confirm Multi-line Paste", isOn: $draft.confirmMultilinePaste)
                    Toggle("Show Real Shell Syntax Hints", isOn: $draft.showShellSyntaxHints)
                    Toggle("Restore Workspace on Launch", isOn: $draft.restoreWorkspaceOnStart)
                    Toggle("Show macOS Menu Bar Icon", isOn: $draft.showMenuBarItem)
                }
            }
            .onChange(of: draft) { newValue in
                appState.updateSettings(newValue)
            }
        }
        .padding(18)
        .frame(width: 520, height: 500)
        .onAppear {
            draft = appState.settings
        }
    }
}

public struct CommandPaletteSheetView: View {
    @ObservedObject public var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var query: String = ""

    private struct CommandItem: Identifiable {
        let id = UUID()
        let title: String
        let subtitle: String
        let action: () -> Void
    }

    private var commands: [CommandItem] {
        var items: [CommandItem] = [
            CommandItem(title: "New Tab", subtitle: "Open default shell in new tab") { appState.openNewTab() },
            CommandItem(title: "Split Right", subtitle: "Split focused pane horizontally") { appState.splitFocusedPane(direction: .horizontal) },
            CommandItem(title: "Split Down", subtitle: "Split focused pane vertically") { appState.splitFocusedPane(direction: .vertical) },
            CommandItem(title: "Duplicate Tab", subtitle: "Open new tab in current directory") { appState.duplicateActiveTab() },
            CommandItem(title: "Toggle Sidebar", subtitle: "Show or hide workspace sidebar") { appState.toggleSidebar() },
            CommandItem(title: "Toggle Focus Mode", subtitle: "Hide chrome around terminals") { appState.focusMode.toggle() },
            CommandItem(title: "Open System Doctor", subtitle: "Inspect macOS PTY & shell readiness") { appState.activeSheet = .doctor },
            CommandItem(title: "Open Environment Inspector", subtitle: "Inspect & diff environment variables") { appState.activeSheet = .environmentInspector },
            CommandItem(title: "Open Settings", subtitle: "Themes, fonts, transparency & behavior") { appState.activeSheet = .settings },
        ]
        for profile in appState.profiles where profile.available {
            items.append(
                CommandItem(title: "Launch \(profile.name)", subtitle: profile.executablePath) {
                    appState.openNewTab(profileId: profile.id)
                }
            )
        }
        if query.isEmpty { return items }
        let q = query.lowercased()
        return items.filter { $0.title.lowercased().contains(q) || $0.subtitle.lowercased().contains(q) }
    }

    public var body: some View {
        VStack(spacing: 10) {
            TextField("Type a command or shell profile...", text: $query)
                .textFieldStyle(.roundedBorder)

            List(commands) { cmd in
                Button {
                    dismiss()
                    cmd.action()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(cmd.title)
                            .font(.subheadline.bold())
                        Text(cmd.subtitle)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(width: 480, height: 380)
    }
}

public struct MenuBarPopoverView: View {
    @ObservedObject public var appState: AppState
    public let onOpenMainWindow: () -> Void

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                AppLogoView(size: 20)
                Text("tCosmos")
                    .font(.headline)
                Spacer()
                Button("Open Dashboard") {
                    onOpenMainWindow()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            Divider()

            Text("QUICK LAUNCH SHELL")
                .font(.caption2.bold())
                .foregroundColor(.secondary)

            ForEach(appState.profiles.filter(\.available).prefix(6)) { profile in
                Button {
                    appState.openNewTab(profileId: profile.id)
                    onOpenMainWindow()
                } label: {
                    HStack {
                        Text(profile.name)
                            .font(.subheadline)
                        Spacer()
                        Text(profile.shell.badge)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 3)
                }
                .buttonStyle(.plain)
            }

            Divider()

            HStack {
                Text("Active Sessions: \(appState.sessions.values.filter { $0.state == .running }.count)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.caption)
            }
        }
        .padding(14)
        .frame(width: 320)
    }
}
