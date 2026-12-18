import AppKit
import SwiftUI

public struct AppLogoView: View {
    public var size: CGFloat = 24

    public init(size: CGFloat = 24) {
        self.size = size
    }

    public var body: some View {
        Canvas { ctx, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            let center = CGPoint(x: w / 2, y: h / 2)

            var ring = Path()
            ring.addEllipse(in: CGRect(x: -w * 0.44, y: -h * 0.17, width: w * 0.88, height: h * 0.34))
            let ringTransform = CGAffineTransform(translationX: center.x, y: center.y)
                .rotated(by: -32 * .pi / 180)
            ctx.stroke(
                ring.applying(ringTransform),
                with: .color(CosmosBrandTheme.skyAccent),
                lineWidth: max(1.1, size * 0.055)
            )

            let coreR = w * 0.27
            let coreRect = CGRect(x: center.x - coreR, y: center.y - coreR, width: coreR * 2, height: coreR * 2)
            let corePath = Path(ellipseIn: coreRect)
            let gradCenter = CGPoint(x: w * 0.50, y: h * 0.45)
            ctx.fill(
                corePath,
                with: .radialGradient(
                    Gradient(colors: [Color(red: 0.118, green: 0.227, blue: 0.373), CosmosBrandTheme.deepCharcoal]),
                    center: gradCenter,
                    startRadius: 0,
                    endRadius: coreR * 1.15
                )
            )
            ctx.stroke(corePath, with: .color(CosmosBrandTheme.royalBlue), lineWidth: max(1.2, size * 0.062))

            // Scale 0..100 Observatory glyph coordinates 1.2x around (50, 50)
            let pt: (CGFloat, CGFloat) -> CGPoint = { x, y in
                let sx = 50.0 + (x - 50.0) * 1.2
                let sy = 50.0 + (y - 50.0) * 1.2
                return CGPoint(x: sx * 0.01 * w, y: sy * 0.01 * h)
            }

            var tPath = Path()
            tPath.move(to: pt(48.0, 36.0))
            tPath.addLine(to: pt(48.0, 42.2))
            tPath.addLine(to: pt(54.0, 42.2))
            tPath.addLine(to: pt(54.0, 45.4))
            tPath.addLine(to: pt(48.0, 45.4))
            tPath.addLine(to: pt(48.0, 55.2))
            tPath.addCurve(to: pt(52.3, 59.1), control1: pt(48.0, 57.8), control2: pt(49.5, 59.1))
            tPath.addCurve(to: pt(55.8, 58.2), control1: pt(53.6, 59.1), control2: pt(54.8, 58.8))
            tPath.addLine(to: pt(56.8, 61.2))
            tPath.addCurve(to: pt(51.3, 62.5), control1: pt(55.3, 62.0), control2: pt(53.4, 62.5))
            tPath.addCurve(to: pt(44.0, 55.3), control1: pt(46.4, 62.5), control2: pt(44.0, 59.9))
            tPath.addLine(to: pt(44.0, 45.4))
            tPath.addLine(to: pt(40.3, 45.4))
            tPath.addCurve(to: pt(44.0, 42.2), control1: pt(40.5, 43.7), control2: pt(41.6, 42.5))
            tPath.addLine(to: pt(44.0, 37.8))
            tPath.closeSubpath()

            ctx.fill(tPath, with: .color(Color(red: 0.941, green: 0.976, blue: 1.0)))

            let nodeCenter = pt(57.6, 43.8)
            let haloR = max(1.1, size * 0.053)
            let haloRect = CGRect(x: nodeCenter.x - haloR, y: nodeCenter.y - haloR, width: haloR * 2, height: haloR * 2)
            ctx.fill(Path(ellipseIn: haloRect), with: .color(CosmosBrandTheme.skyAccent.opacity(0.22)))

            let nodeR = max(0.7, size * 0.030)
            let nodeRect = CGRect(x: nodeCenter.x - nodeR, y: nodeCenter.y - nodeR, width: nodeR * 2, height: nodeR * 2)
            ctx.fill(Path(ellipseIn: nodeRect), with: .color(CosmosBrandTheme.skyAccent))
        }
        .frame(width: size, height: size)
    }
}

// MARK: - System Doctor

public struct DoctorSheetView: View {
    @ObservedObject public var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    public var body: some View {
        let report = appState.buildDoctorReport()
        let homeDir = ShellDiscoveryService.currentUserInfo().homeDirectory
        let redact: (String) -> String = { text in
            guard !homeDir.isEmpty else { return text }
            return text.replacingOccurrences(of: homeDir, with: "~")
        }

        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "stethoscope")
                    .foregroundColor(CosmosUI.accent)
                Text("System Doctor (Read-Only)")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(CosmosUI.textPrimary)
                Spacer()
                CosmosIconButton(systemImage: "xmark", help: "Close", size: 11, boxSize: 24) {
                    dismiss()
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .overlay(alignment: .bottom) { Rectangle().fill(CosmosUI.border).frame(height: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                        CosmosStatCard(label: "Operating System", value: report.osVersion)
                        CosmosStatCard(label: "Architecture", value: report.architecture)
                        CosmosStatCard(
                            label: "POSIX PTY",
                            value: report.ptySupported ? "Ready" : "Unavailable",
                            valueColor: report.ptySupported ? CosmosUI.success : CosmosUI.danger
                        )
                        CosmosStatCard(
                            label: "libproc CWD",
                            value: report.procCwdSupported ? "Enabled" : "Unavailable",
                            valueColor: report.procCwdSupported ? CosmosUI.success : CosmosUI.warning
                        )
                    }

                    ForEach(report.notes, id: \.self) { note in
                        CosmosInfoBox(note)
                    }

                    // Discovered Shells
                    VStack(alignment: .leading, spacing: 8) {
                        Text("DISCOVERED SHELL PROFILES")
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(0.6)
                            .foregroundColor(CosmosUI.textMuted)

                        VStack(spacing: 4) {
                            ForEach(report.profiles) { p in
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(p.available ? CosmosUI.success : CosmosUI.danger)
                                        .frame(width: 7, height: 7)
                                    CosmosShellBadge(p.shell.badge)
                                    Text(p.name)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(CosmosUI.textPrimary)
                                    if let ver = p.version {
                                        Text(ver)
                                            .font(.system(size: 10.5))
                                            .foregroundColor(CosmosUI.textMuted)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text(redact(p.executable ?? "-"))
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(CosmosUI.textSecondary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 6).fill(CosmosUI.bgElevated))
                            }
                        }
                    }

                    if !appState.recentFailureReports.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("RECENT LAUNCH FAILURES")
                                .font(.system(size: 10.5, weight: .semibold))
                                .tracking(0.6)
                                .foregroundColor(CosmosUI.danger)

                            VStack(spacing: 4) {
                                ForEach(appState.recentFailureReports.prefix(10)) { failure in
                                    HStack(spacing: 8) {
                                        CosmosShellBadge(failure.stage.rawValue, color: CosmosUI.danger)
                                        Text(failure.profileName)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(CosmosUI.textPrimary)
                                        Text(redact(failure.stageSummary))
                                            .font(.system(size: 11.5))
                                            .foregroundColor(CosmosUI.textSecondary)
                                            .lineLimit(1)
                                        Spacer()
                                        if let code = failure.exitCode {
                                            CosmosShellBadge("exit \(code)", color: CosmosUI.danger)
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(CosmosUI.danger.opacity(0.08)))
                                }
                            }
                        }
                    }

                    // Diagnostic Events
                    VStack(alignment: .leading, spacing: 8) {
                        Text("STRUCTURED DIAGNOSTIC EVENTS")
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(0.6)
                            .foregroundColor(CosmosUI.textMuted)

                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(report.recentEvents.prefix(40)) { evt in
                                HStack(alignment: .top, spacing: 8) {
                                    Text(evt.level.rawValue.uppercased())
                                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                        .foregroundColor(
                                            evt.level == .error ? CosmosUI.danger :
                                                (evt.level == .warn ? CosmosUI.warning : CosmosUI.accent)
                                        )
                                        .frame(width: 42, alignment: .leading)
                                    Text(evt.category)
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundColor(CosmosUI.textSecondary)
                                    Text(redact(evt.message))
                                        .font(.system(size: 11.5))
                                        .foregroundColor(CosmosUI.textPrimary)
                                        .textSelection(.enabled)
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, 3)
                            }
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 8).fill(CosmosUI.bgRoot))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CosmosUI.border, lineWidth: 1))
                    }
                }
                .padding(18)
            }

            // Footer
            HStack {
                Button(copied ? "Copied Redacted Report!" : "Copy Redacted Report") {
                    var lines: [String] = [
                        "tCosmos macOS System Doctor Report (Redacted)",
                        "OS: \(report.osVersion) (\(report.architecture))",
                        "PTY: \(report.ptySupported) | libproc CWD: \(report.procCwdSupported)",
                        "",
                        "Profiles:"
                    ]
                    for p in report.profiles {
                        lines.append("  - \(p.name) [\(p.available ? "ready" : "missing")] \(redact(p.executable ?? "-"))")
                    }
                    lines.append("")
                    lines.append("Recent Events:")
                    for e in report.recentEvents.prefix(40) {
                        lines.append("  [\(e.level.rawValue.uppercased())] \(e.category): \(redact(e.message))")
                    }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
                    copied = true
                }
                .buttonStyle(CosmosSecondaryButtonStyle())

                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(CosmosPrimaryButtonStyle())
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .overlay(alignment: .top) { Rectangle().fill(CosmosUI.border).frame(height: 1) }
        }
        .frame(width: 780, height: 600)
        .background(CosmosUI.bgSurface)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Environment Inspector

public struct EnvironmentInspectorSheetView: View {
    @ObservedObject public var appState: AppState
    public let initialMode: EnvironmentBaseMode
    public let initialTab: EnvInspectorTab
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab: EnvInspectorTab = .variables
    @State private var selectedMode: EnvironmentBaseMode = .inherit
    @State private var selectedProfileId: String = ""
    @State private var compareAgainst: EnvironmentBaseMode = .fresh
    @State private var revealNonSensitiveValues: Bool = false
    @State private var searchFilter: String = ""

    public init(
        appState: AppState,
        initialMode: EnvironmentBaseMode = .inherit,
        initialTab: EnvInspectorTab = .variables
    ) {
        self.appState = appState
        self.initialMode = initialMode
        self.initialTab = initialTab
    }

    private var activeOverlays: [EnvOverlayOp] {
        appState.profiles.first(where: { $0.id == selectedProfileId })?.envOverlays ?? []
    }

    public var body: some View {
        let report = EnvironmentService.inspect(
            mode: selectedMode,
            overlays: activeOverlays,
            includeValues: revealNonSensitiveValues
        )
        let diff = EnvironmentService.compare(baseMode: selectedMode, targetMode: compareAgainst)
        let largestVar = report.variables.max(by: { $0.byteCount < $1.byteCount })
        let filteredVars = report.variables.filter {
            searchFilter.isEmpty || $0.name.localizedCaseInsensitiveContains(searchFilter)
        }

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "square.stack.3d.up")
                    .foregroundColor(CosmosUI.accent)
                Text("Environment Inspector & Diff")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(CosmosUI.textPrimary)
                Spacer()
                CosmosIconButton(systemImage: "xmark", help: "Close", size: 11, boxSize: 24) {
                    dismiss()
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .overlay(alignment: .bottom) { Rectangle().fill(CosmosUI.border).frame(height: 1) }

            // Subtabs
            HStack(spacing: 6) {
                ForEach(EnvInspectorTab.allCases) { tab in
                    Button {
                        selectedTab = tab
                    } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 12, weight: selectedTab == tab ? .semibold : .regular))
                            .foregroundColor(selectedTab == tab ? CosmosUI.textPrimary : CosmosUI.textSecondary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(selectedTab == tab ? CosmosUI.bgActive : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(selectedTab == tab ? CosmosUI.borderStrong : Color.clear, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .overlay(alignment: .bottom) { Rectangle().fill(CosmosUI.border).frame(height: 1) }

            // Controls Row
            HStack(spacing: 12) {
                Picker("Base Mode", selection: $selectedMode) {
                    ForEach(EnvironmentBaseMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 240)

                Picker("Profile Overlays", selection: $selectedProfileId) {
                    Text("No Profile Overlay").tag("")
                    ForEach(appState.profiles) { p in
                        Text(p.name).tag(p.id)
                    }
                }
                .frame(width: 200)

                Spacer()

                if selectedTab == .variables {
                    Toggle("Reveal Non-Sensitive", isOn: $revealNonSensitiveValues)
                        .font(.system(size: 11.5))
                } else if selectedTab == .compareModes {
                    Picker("Compare vs", selection: $compareAgainst) {
                        ForEach(EnvironmentBaseMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .frame(width: 170)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)

            // Body
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if selectedTab == .variables {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                            CosmosStatCard(label: "Variables", value: "\(report.variableCount)")
                            CosmosStatCard(label: "Block Size", value: "\(report.totalBytes) B")
                            CosmosStatCard(
                                label: "Largest Variable",
                                value: largestVar.map { "\($0.name) (\($0.byteCount)B)" } ?? "-"
                            )
                            CosmosStatCard(
                                label: "PATH Entries / Dupes",
                                value: "\(report.pathDiagnostics.entryCount) / \(report.pathDiagnostics.duplicateCount)",
                                valueColor: report.pathDiagnostics.missingCount > 0 ? CosmosUI.warning : CosmosUI.textPrimary
                            )
                        }

                        ForEach(report.warnings, id: \.self) { warning in
                            CosmosInfoBox(warning, isWarning: true)
                        }

                        TextField("Filter variable name...", text: $searchFilter)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 6).fill(CosmosUI.bgRoot))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(CosmosUI.borderStrong, lineWidth: 1))

                        VStack(spacing: 4) {
                            ForEach(filteredVars) { v in
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 8) {
                                        Text(v.name)
                                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                            .foregroundColor(CosmosUI.textPrimary)
                                        Spacer()
                                        if v.isSensitive {
                                            CosmosShellBadge("SENSITIVE", color: CosmosUI.warning, monospaced: false)
                                        }
                                        Text("\(v.byteCount) B")
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundColor(CosmosUI.textMuted)
                                    }
                                    if let preview = v.valuePreview {
                                        Text(preview)
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(CosmosUI.textSecondary)
                                            .textSelection(.enabled)
                                            .lineLimit(2)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 6).fill(CosmosUI.bgElevated))
                            }
                        }
                    } else if selectedTab == .pathAnalysis {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                            CosmosStatCard(label: "PATH Entries", value: "\(report.pathDiagnostics.entryCount)")
                            CosmosStatCard(
                                label: "Missing Dirs",
                                value: "\(report.pathDiagnostics.missingCount)",
                                valueColor: report.pathDiagnostics.missingCount > 0 ? CosmosUI.warning : CosmosUI.success
                            )
                            CosmosStatCard(
                                label: "Duplicates",
                                value: "\(report.pathDiagnostics.duplicateCount)",
                                valueColor: report.pathDiagnostics.duplicateCount > 0 ? CosmosUI.warning : CosmosUI.success
                            )
                            CosmosStatCard(label: "PATH Size", value: "\(report.pathDiagnostics.totalBytes) B")
                        }

                        VStack(spacing: 4) {
                            ForEach(report.pathDiagnostics.entries) { entry in
                                HStack(spacing: 8) {
                                    Text("#\(entry.index + 1)")
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundColor(CosmosUI.textMuted)
                                        .frame(width: 28, alignment: .leading)
                                    Text(entry.raw.isEmpty ? "<empty>" : entry.raw)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundColor(entry.exists ? CosmosUI.textPrimary : CosmosUI.textSecondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    if entry.isEmpty {
                                        CosmosShellBadge("EMPTY", color: CosmosUI.danger, monospaced: false)
                                    }
                                    if entry.isDuplicate {
                                        CosmosShellBadge("DUPLICATE", color: CosmosUI.warning, monospaced: false)
                                    }
                                    if !entry.isEmpty && !entry.exists {
                                        CosmosShellBadge("MISSING", color: CosmosUI.danger, monospaced: false)
                                    } else if entry.exists {
                                        CosmosShellBadge("OK", color: CosmosUI.success, monospaced: false)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 6).fill(CosmosUI.bgElevated))
                            }
                        }
                    } else {
                        let delta = diff.targetTotalBytes - diff.baseTotalBytes
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                            CosmosStatCard(label: "Byte Delta", value: "\(delta >= 0 ? "+" : "")\(delta) B")
                            CosmosStatCard(label: "Added", value: "\(diff.added.count)", valueColor: CosmosUI.success)
                            CosmosStatCard(label: "Removed", value: "\(diff.removed.count)", valueColor: CosmosUI.danger)
                            CosmosStatCard(label: "Changed / Same", value: "\(diff.changed.count) / \(diff.unchangedCount)")
                        }

                        CosmosInfoBox("Diff compares variable names and byte sizes only — sensitive values are never exposed.")

                        if !diff.added.isEmpty {
                            DiffSectionView(title: "ADDED IN \(compareAgainst.label.uppercased())", items: diff.added, prefix: "+", color: CosmosUI.success)
                        }
                        if !diff.removed.isEmpty {
                            DiffSectionView(title: "REMOVED FROM \(selectedMode.label.uppercased())", items: diff.removed, prefix: "-", color: CosmosUI.danger)
                        }
                        if !diff.changed.isEmpty {
                            DiffSectionView(title: "CHANGED SIZE", items: diff.changed, prefix: "~", color: CosmosUI.warning)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }

            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(CosmosPrimaryButtonStyle())
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .overlay(alignment: .top) { Rectangle().fill(CosmosUI.border).frame(height: 1) }
        }
        .frame(width: 820, height: 600)
        .background(CosmosUI.bgSurface)
        .preferredColorScheme(.dark)
        .onAppear {
            selectedMode = initialMode
            selectedTab = initialTab
        }
    }
}

private struct DiffSectionView: View {
    let title: String
    let items: [EnvDiffItem]
    let prefix: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundColor(CosmosUI.textMuted)
            VStack(spacing: 4) {
                ForEach(items) { item in
                    HStack {
                        Text("\(prefix) \(item.name)")
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundColor(color)
                        Spacer()
                        Text("\(item.baseBytes ?? 0) B → \(item.targetBytes ?? 0) B")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(CosmosUI.textSecondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(CosmosUI.bgElevated))
                }
            }
        }
    }
}

// MARK: - Profile Editor

public struct ProfileEditorSheetView: View {
    @ObservedObject public var appState: AppState
    public let existingProfile: ShellProfile?
    @Environment(\.dismiss) private var dismiss

    @State private var name: String = ""
    @State private var shell: ShellKind = .zsh
    @State private var executablePath: String = "/bin/zsh"
    @State private var args: [String] = ["-l"]
    @State private var newArg: String = ""
    @State private var cwdType: String = "home"
    @State private var defaultCwd: String = ""
    @State private var envMode: EnvironmentBaseMode = .inherit
    @State private var closePolicy: ClosePolicy = .confirmIfActive
    @State private var envOverlays: [EnvOverlayOp] = []
    @State private var overlayOpKind: String = "set"
    @State private var overlayName: String = ""
    @State private var overlayValue: String = ""
    @State private var themeId: String = "default"
    @State private var accentColor: Color = CosmosUI.accent
    @State private var setAsDefault: Bool = false

    private var isBuiltin: Bool {
        existingProfile?.isBuiltin ?? false
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "slider.horizontal.3")
                    .foregroundColor(CosmosUI.accent)
                Text(existingProfile.map { "Edit Profile — \($0.name)" } ?? "New Custom Shell Profile")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(CosmosUI.textPrimary)
                Spacer()
                CosmosIconButton(systemImage: "xmark", help: "Close", size: 11, boxSize: 24) {
                    dismiss()
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .overlay(alignment: .bottom) { Rectangle().fill(CosmosUI.border).frame(height: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        LabeledField(label: "Profile Name") {
                            TextField("Profile Name", text: $name)
                                .textFieldStyle(.plain)
                                .cosmosFieldStyle()
                        }
                        LabeledField(label: "Shell Family") {
                            Picker("Shell Kind", selection: $shell) {
                                ForEach(ShellKind.allCases) { kind in
                                    Text(kind.displayName).tag(kind)
                                }
                            }
                            .labelsHidden()
                            .disabled(isBuiltin)
                        }
                        .frame(width: 190)
                    }

                    LabeledField(label: isBuiltin ? "Absolute Executable Path (discovered natively)" : "Absolute Executable Path") {
                        TextField("/opt/homebrew/bin/zsh", text: $executablePath)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .cosmosFieldStyle()
                            .disabled(isBuiltin)
                            .opacity(isBuiltin ? 0.65 : 1.0)
                    }

                    // Arguments chip list
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Structured Arguments")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(CosmosUI.textSecondary)

                        if !args.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(Array(args.enumerated()), id: \.offset) { idx, arg in
                                        HStack(spacing: 5) {
                                            Text(arg)
                                                .font(.system(size: 11, design: .monospaced))
                                            Button {
                                                args.remove(at: idx)
                                            } label: {
                                                Image(systemName: "xmark")
                                                    .font(.system(size: 9, weight: .bold))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(RoundedRectangle(cornerRadius: 5).fill(CosmosUI.bgElevated))
                                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(CosmosUI.borderStrong, lineWidth: 1))
                                    }
                                }
                            }
                        }

                        HStack(spacing: 6) {
                            TextField("Add argument, e.g. -l or --no-rcs", text: $newArg)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12, design: .monospaced))
                                .cosmosFieldStyle()
                                .onSubmit { addArg() }
                            Button("Add Arg", action: addArg)
                                .buttonStyle(CosmosSecondaryButtonStyle())
                        }
                    }

                    HStack(spacing: 12) {
                        LabeledField(label: "Starting Directory") {
                            Picker("Starting Directory", selection: $cwdType) {
                                Text("User Home Directory").tag("home")
                                Text("Explicit Path").tag("explicit")
                            }
                            .labelsHidden()
                        }
                        if cwdType == "explicit" {
                            LabeledField(label: "Explicit Directory Path") {
                                TextField("~/Developer/project", text: $defaultCwd)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 12, design: .monospaced))
                                    .cosmosFieldStyle()
                            }
                        }
                    }

                    HStack(spacing: 12) {
                        LabeledField(label: "Environment Base Mode") {
                            Picker("Env Mode", selection: $envMode) {
                                ForEach(EnvironmentBaseMode.allCases) { m in
                                    Text(m.label).tag(m)
                                }
                            }
                            .labelsHidden()
                        }
                        LabeledField(label: "Close Policy") {
                            Picker("Close Policy", selection: $closePolicy) {
                                ForEach(ClosePolicy.allCases) { cp in
                                    Text(cp.label).tag(cp)
                                }
                            }
                            .labelsHidden()
                        }
                    }

                    // Environment Overlays
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Declarative Environment Overlays")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(CosmosUI.textSecondary)

                        ForEach(envOverlays) { op in
                            HStack {
                                Text(op.opLabel)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(CosmosUI.textPrimary)
                                Spacer()
                                CosmosIconButton(systemImage: "trash", help: "Remove", size: 10.5, boxSize: 20, tint: CosmosUI.danger) {
                                    envOverlays.removeAll { $0.id == op.id }
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 5).fill(CosmosUI.bgElevated))
                        }

                        HStack(spacing: 6) {
                            Picker("Op", selection: $overlayOpKind) {
                                Text("SET").tag("set")
                                Text("UNSET").tag("remove")
                                Text("PREPEND PATH").tag("prependPath")
                                Text("APPEND PATH").tag("appendPath")
                            }
                            .labelsHidden()
                            .frame(width: 130)

                            TextField("VAR_NAME", text: $overlayName)
                                .textFieldStyle(.plain)
                                .font(.system(size: 11.5, design: .monospaced))
                                .cosmosFieldStyle()
                                .frame(width: 130)

                            if overlayOpKind != "remove" {
                                TextField("Value or path entry", text: $overlayValue)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .cosmosFieldStyle()
                            }

                            Button("Add") { addOverlay() }
                                .buttonStyle(CosmosSecondaryButtonStyle())
                        }
                    }

                    HStack(spacing: 12) {
                        LabeledField(label: "Default Color Profile") {
                            Picker("Theme", selection: $themeId) {
                                Text("Follow App Default").tag("default")
                                ForEach(TerminalThemePreset.allPresets) { preset in
                                    Text(preset.label).tag(preset.id)
                                }
                            }
                            .labelsHidden()
                        }

                        LabeledField(label: "Tab & Profile Accent") {
                            HStack {
                                ColorPicker("", selection: $accentColor, supportsOpacity: false)
                                    .labelsHidden()
                                Text(accentColor.hexString ?? "#38BDF8")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundColor(CosmosUI.textSecondary)
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(CosmosUI.bgRoot))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(CosmosUI.borderStrong, lineWidth: 1))
                        }
                        .frame(width: 170)
                    }

                    Toggle("Set as default shell profile", isOn: $setAsDefault)
                        .font(.system(size: 12))
                }
                .padding(18)
            }

            HStack {
                if let existing = existingProfile {
                    Button(existing.isBuiltin ? "Reset Overrides" : "Delete Profile") {
                        appState.deleteProfile(existing.id)
                        dismiss()
                    }
                    .buttonStyle(CosmosDangerButtonStyle())
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(CosmosSecondaryButtonStyle())
                Button("Save Profile") {
                    let profile = ShellProfile(
                        id: existingProfile?.id ?? "custom.\(UUID().uuidString.prefix(8))",
                        name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? shell.displayName : name.trimmingCharacters(in: .whitespacesAndNewlines),
                        shell: shell,
                        executablePath: executablePath.trimmingCharacters(in: .whitespacesAndNewlines),
                        args: args,
                        defaultCwd: cwdType == "explicit" && !defaultCwd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? defaultCwd.trimmingCharacters(in: .whitespacesAndNewlines)
                            : nil,
                        envMode: envMode,
                        envOverlays: envOverlays,
                        themeId: themeId,
                        accentColorHex: accentColor.hexString,
                        closePolicy: closePolicy,
                        isBuiltin: isBuiltin
                    )
                    appState.saveProfile(profile, setAsDefault: setAsDefault)
                    dismiss()
                }
                .buttonStyle(CosmosPrimaryButtonStyle())
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .overlay(alignment: .top) { Rectangle().fill(CosmosUI.border).frame(height: 1) }
        }
        .frame(width: 640, height: 610)
        .background(CosmosUI.bgSurface)
        .preferredColorScheme(.dark)
        .onAppear {
            if let existing = existingProfile {
                name = existing.name
                shell = existing.shell
                executablePath = existing.executablePath
                args = existing.args
                if let cwd = existing.defaultCwd, !cwd.isEmpty {
                    cwdType = "explicit"
                    defaultCwd = cwd
                } else {
                    cwdType = "home"
                    defaultCwd = ""
                }
                envMode = existing.envMode
                closePolicy = existing.closePolicy
                envOverlays = existing.envOverlays
                themeId = existing.themeId
                accentColor = Color(hexString: existing.resolvedAccentHex) ?? CosmosUI.accent
                setAsDefault = existing.id == appState.defaultProfileId
            }
        }
    }

    private func addArg() {
        let trimmed = newArg.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        args.append(trimmed)
        newArg = ""
    }

    private func addOverlay() {
        let k = overlayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return }
        switch overlayOpKind {
        case "remove":
            envOverlays.append(.remove(name: k))
        case "prependPath":
            envOverlays.append(.prependPath(name: k, entry: overlayValue))
        case "appendPath":
            envOverlays.append(.appendPath(name: k, entry: overlayValue))
        default:
            envOverlays.append(.set(name: k, value: overlayValue))
        }
        overlayName = ""
        overlayValue = ""
    }
}

// MARK: - Settings & Appearance

public struct SettingsSheetView: View {
    @ObservedObject public var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AppSettings = AppSettings()

    private let fontPresets = ["SF Mono", "Menlo", "JetBrains Mono", "Cascadia Code", "Fira Code", "Monaco"]

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "gearshape")
                    .foregroundColor(CosmosUI.accent)
                Text("tCosmos Settings — Color Profiles & Transparency")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(CosmosUI.textPrimary)
                Spacer()
                CosmosIconButton(systemImage: "xmark", help: "Close", size: 11, boxSize: 24) {
                    appState.updateSettings(draft)
                    dismiss()
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .overlay(alignment: .bottom) { Rectangle().fill(CosmosUI.border).frame(height: 1) }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    CosmosInfoBox("Color profiles, fonts, background transparency, and macOS vibrancy apply immediately. Right-click any tab or click a pane's palette icon to theme individual terminals.")

                    // Theme Swatch Picker
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Default Terminal Color Profile (macOS Classic & Developer Themes)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(CosmosUI.textSecondary)

                        ThemeSwatchGridPicker(
                            selectedThemeId: draft.themeId,
                            includeAppDefaultOption: false,
                            compact: false,
                            columnsCount: 3
                        ) { newId in
                            if let newId {
                                draft.themeId = newId
                            }
                        }
                    }

                    // Transparency & macOS Glass Card
                    SettingsCard(title: "Transparency & macOS Translucent Vibrancy") {
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text("Terminal Background Opacity:")
                                        .font(.system(size: 12))
                                        .foregroundColor(CosmosUI.textSecondary)
                                    Text("\(Int(draft.terminalOpacity * 100))%")
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundColor(CosmosUI.textPrimary)
                                }
                                Slider(value: $draft.terminalOpacity, in: 0.35...1.0, step: 0.01)
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("macOS Glass / Vibrancy Backdrop")
                                    .font(.system(size: 12))
                                    .foregroundColor(CosmosUI.textSecondary)
                                Picker("Backdrop", selection: Binding(
                                    get: { draft.backdropEffect },
                                    set: { effect in
                                        draft.backdropEffect = effect
                                        if effect != .none && draft.terminalOpacity >= 0.99 {
                                            draft.terminalOpacity = 0.84
                                        }
                                    }
                                )) {
                                    ForEach(BackdropEffect.allCases) { eff in
                                        Text(eff.label).tag(eff)
                                    }
                                }
                                .labelsHidden()
                            }
                            .frame(width: 245)
                        }

                        Toggle(
                            "Also make sidebar, tab bar & status bar translucent (follows opacity slider above)",
                            isOn: Binding(
                                get: { draft.translucentChrome },
                                set: { val in
                                    draft.translucentChrome = val
                                    if val && draft.terminalOpacity >= 0.99 {
                                        draft.terminalOpacity = 0.84
                                    }
                                }
                            )
                        )
                        .font(.system(size: 12))

                        HStack(spacing: 18) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Ambient Terminal Effect")
                                    .font(.system(size: 12))
                                    .foregroundColor(CosmosUI.textSecondary)
                                Picker("Ambient Effect", selection: $draft.ambientEffect) {
                                    ForEach(AmbientEffect.allCases) { eff in
                                        Text(eff.label).tag(eff)
                                    }
                                }
                                .labelsHidden()
                            }
                            .frame(width: 190)

                            if draft.ambientEffect != .none {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text("Effect Intensity:")
                                            .font(.system(size: 12))
                                            .foregroundColor(CosmosUI.textSecondary)
                                        Text("\(Int(draft.ambientEffectIntensity * 100))%")
                                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                                            .foregroundColor(CosmosUI.textPrimary)
                                    }
                                    Slider(value: $draft.ambientEffectIntensity, in: 0.15...1.0, step: 0.05)
                                }
                            }
                        }
                    }

                    // Typography & Cursor Card
                    SettingsCard(title: "Typography, Scrollback & Cursor") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Font Family")
                                .font(.system(size: 12))
                                .foregroundColor(CosmosUI.textSecondary)
                            TextField("Font Family", text: $draft.fontFamily)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12, design: .monospaced))
                                .cosmosFieldStyle()

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(fontPresets, id: \.self) { font in
                                        Button(font) {
                                            draft.fontFamily = font
                                        }
                                        .font(.system(size: 11, design: .monospaced))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(
                                            RoundedRectangle(cornerRadius: 5)
                                                .fill(draft.fontFamily == font ? CosmosUI.bgActive : CosmosUI.bgRoot)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 5)
                                                .stroke(draft.fontFamily == font ? CosmosUI.accent : CosmosUI.borderStrong, lineWidth: 1)
                                        )
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }

                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Font Size (pt)")
                                    .font(.system(size: 12))
                                    .foregroundColor(CosmosUI.textSecondary)
                                HStack {
                                    Stepper("\(Int(draft.fontSize)) pt", value: $draft.fontSize, in: 9...28, step: 1)
                                        .font(.system(size: 12, design: .monospaced))
                                }
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Line Height (\(String(format: "%.2f", draft.lineHeight)))")
                                    .font(.system(size: 12))
                                    .foregroundColor(CosmosUI.textSecondary)
                                Slider(value: $draft.lineHeight, in: 1.0...1.8, step: 0.05)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Scrollback Lines")
                                    .font(.system(size: 12))
                                    .foregroundColor(CosmosUI.textSecondary)
                                TextField("10000", value: $draft.scrollbackLines, format: .number)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 12, design: .monospaced))
                                    .cosmosFieldStyle()
                                    .frame(width: 95)
                            }
                        }

                        HStack(spacing: 16) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Cursor Style")
                                    .font(.system(size: 12))
                                    .foregroundColor(CosmosUI.textSecondary)
                                Picker("Cursor Style", selection: $draft.cursorStyle) {
                                    ForEach(CursorStyle.allCases) { style in
                                        Text(style.label).tag(style)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .frame(width: 240)
                            }

                            Toggle("Blink Cursor", isOn: $draft.cursorBlink)
                                .font(.system(size: 12))
                                .padding(.top, 16)

                            Spacer()
                        }
                    }

                    // Terminal Behavior & Integration Card
                    SettingsCard(title: "Behavior, Safety & Shell Integration") {
                        LabeledField(label: "Default Close Policy") {
                            Picker("Close Policy", selection: $draft.defaultClosePolicy) {
                                ForEach(ClosePolicy.allCases) { cp in
                                    Text(cp.label).tag(cp)
                                }
                            }
                            .labelsHidden()
                        }

                        LabeledField(label: "Sleep Idle Unfocused Tabs") {
                            Picker("Sleep Idle Unfocused Tabs", selection: $draft.tabSleepTimeoutMinutes) {
                                Text("Off (Never auto-sleep)").tag(0)
                                Text("After 5 minutes").tag(5)
                                Text("After 15 minutes (Recommended)").tag(15)
                                Text("After 30 minutes").tag(30)
                                Text("After 1 hour").tag(60)
                            }
                            .labelsHidden()
                        }

                        Toggle("Confirm before pasting multi-line text (never appends Enter automatically)", isOn: $draft.confirmMultilinePaste)
                        Toggle("Copy selection to clipboard automatically", isOn: $draft.copyOnSelect)
                        Toggle("Option key acts as Meta (Esc+)", isOn: $draft.optionAsMeta)
                        Toggle("Restore saved workspace layout & last terminal folders on launch", isOn: $draft.restoreWorkspaceOnStart)
                        Toggle("Enable Shell Integration (live OSC 7 folder tracking, command status & duration; never edits ~/.zshrc)", isOn: $draft.shellIntegrationEnabled)
                        Toggle("Keep separate command history per terminal pane", isOn: $draft.separateTerminalHistory)
                        Toggle("Show active shell syntax clarity bar", isOn: $draft.showShellSyntaxHints)
                        Toggle("Show smart tab activity icons & proportional output glow", isOn: $draft.showTabActivityIndicators)
                        Toggle("Show macOS Menu Bar quick-launch item", isOn: $draft.showMenuBarItem)
                    }
                    .font(.system(size: 12))

                    // Software Updates Card
                    SettingsCard(title: "Software Updates") {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Installed version: v\(appState.currentAppVersion)")
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundColor(CosmosUI.textPrimary)
                                Text(updateStatusDescription)
                                    .font(.system(size: 11.5))
                                    .foregroundColor(CosmosUI.textSecondary)
                            }
                            Spacer()
                            if let release = appState.updateStatus.availableRelease {
                                Button {
                                    appState.installAvailableUpdate()
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "arrow.down.circle.fill")
                                        Text("Install v\(release.version) & Restart")
                                    }
                                }
                                .buttonStyle(CosmosPrimaryButtonStyle())
                                .disabled(appState.updateStatus.isBusy)
                            } else {
                                Button {
                                    appState.checkForUpdates(manual: true)
                                } label: {
                                    Text(appState.updateStatus == .checking ? "Checking..." : "Check for Updates")
                                }
                                .buttonStyle(CosmosSecondaryButtonStyle())
                                .disabled(appState.updateStatus.isBusy)
                            }
                        }
                    }
                }
                .padding(18)
            }
            .onChange(of: draft) { newValue in
                var sanitized = newValue
                sanitized.scrollbackLines = min(100_000, max(500, sanitized.scrollbackLines))
                appState.updateSettings(sanitized)
            }

            HStack {
                Spacer()
                Button("Done") {
                    appState.updateSettings(draft)
                    dismiss()
                }
                .buttonStyle(CosmosPrimaryButtonStyle())
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .overlay(alignment: .top) { Rectangle().fill(CosmosUI.border).frame(height: 1) }
        }
        .frame(width: 720, height: 640)
        .background(CosmosUI.bgSurface)
        .preferredColorScheme(.dark)
        .onAppear {
            draft = appState.settings
        }
    }

    private var updateStatusDescription: String {
        switch appState.updateStatus {
        case .idle:
            return "Checks GitHub Releases (macos-v*) automatically."
        case .checking:
            return "Checking GitHub Releases..."
        case .upToDate:
            return "You are running the latest macOS release."
        case .available(let release):
            return "Update available: \(release.tagName)"
        case .downloading(let release, let progress):
            let pct = progress.map { "\(Int(($0 * 100).rounded()))%" } ?? "..."
            return "Downloading \(release.tagName) (\(pct))..."
        case .installing(let release):
            return "Installing \(release.tagName) and restarting..."
        case .failed(let message, _):
            return "Update error: \(message)"
        }
    }
}

private struct SettingsCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(CosmosUI.textPrimary)
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(CosmosUI.bgElevated))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(CosmosUI.borderStrong, lineWidth: 1))
    }
}

private struct LabeledField<Content: View>: View {
    let label: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(CosmosUI.textSecondary)
            content
        }
    }
}

private extension View {
    func cosmosFieldStyle() -> some View {
        self
            .foregroundColor(CosmosUI.textPrimary)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 6).fill(CosmosUI.bgRoot))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(CosmosUI.borderStrong, lineWidth: 1))
    }
}

// MARK: - Command Palette

public struct CommandPaletteSheetView: View {
    @ObservedObject public var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var query: String = ""
    @State private var selectedIndex: Int = 0

    private struct CommandItem: Identifiable {
        let id = UUID()
        let category: String
        let title: String
        let subtitle: String
        let shortcut: String?
        let action: () -> Void
    }

    private var commands: [CommandItem] {
        var items: [CommandItem] = [
            CommandItem(category: "Tab", title: "New Tab", subtitle: "Open default shell in new tab", shortcut: "⌘T") { appState.openNewTab() },
            CommandItem(category: "Tab", title: "Duplicate Active Tab", subtitle: "Clone split layout and live folders", shortcut: "⌘⇧T") { appState.duplicateActiveTab() },
            CommandItem(
                category: "Tab",
                title: appState.activeTab.map { appState.isTabSleeping($0) } == true ? "Wake Active Tab" : "Sleep Active Tab",
                subtitle: "Release or restore shell process & buffer to save memory",
                shortcut: nil
            ) {
                if let tab = appState.activeTab {
                    if appState.isTabSleeping(tab) {
                        appState.wakeTab(tab.tabId)
                    } else {
                        appState.sleepTab(tab.tabId)
                    }
                }
            },
            CommandItem(category: "Tab", title: "Sleep All Idle Background Tabs", subtitle: "Hibernate unfocused tabs at an empty shell prompt", shortcut: nil) {
                appState.sleepInactiveTabs()
            },
            CommandItem(category: "Layout", title: "Split Right", subtitle: "Split focused pane horizontally", shortcut: "⌘D") { appState.splitFocusedPane(direction: .horizontal) },
            CommandItem(category: "Layout", title: "Split Down", subtitle: "Split focused pane vertically", shortcut: "⌘⇧D") { appState.splitFocusedPane(direction: .vertical) },
            CommandItem(category: "Layout", title: "Focus Next Pane", subtitle: "Cycle focus across split panes", shortcut: "⌘]") { appState.focusNextPane(forward: true) },
            CommandItem(category: "Layout", title: "Toggle Pane Zoom", subtitle: "Expand or restore focused split pane", shortcut: "⌘⇧↩") { appState.togglePaneZoom() },
            CommandItem(category: "Layout", title: "Toggle Broadcast Input (Sync Panes)", subtitle: "Mirror typing across split panes in the active tab", shortcut: "⌘⇧B") { appState.toggleTabBroadcast() },
            CommandItem(category: "View", title: "Toggle Sidebar", subtitle: "Expand or collapse left workspace panel", shortcut: "⌘B") { appState.toggleSidebar() },
            CommandItem(category: "View", title: "Open Workspace Exposé", subtitle: "Bird's-eye grid of all open workspaces, tabs, and panes", shortcut: "⌘⇧O") { appState.activeSheet = .expose },
            CommandItem(category: "Appearance", title: appState.settings.ambientEffect == .snowfall ? "Ambient Effect: Disable Snowfall" : "Ambient Effect: Enable Snowfall", subtitle: "Toggle seasonal snowfall overlay in terminal panes", shortcut: nil) {
                var updated = appState.settings
                updated.ambientEffect = (updated.ambientEffect == .snowfall) ? .none : .snowfall
                appState.updateSettings(updated)
            },
            CommandItem(category: "View", title: "Toggle Focus Mode", subtitle: "Hide chrome around terminal panes", shortcut: nil) { appState.focusMode.toggle() },
            CommandItem(category: "View", title: "Find in Terminal", subtitle: "Search terminal scrollback", shortcut: "⌘F") { appState.showSearchBar.toggle() },
            CommandItem(category: "Terminal", title: "Jump to Previous Prompt", subtitle: "Scroll to previous OSC 133 command block", shortcut: "⌘↑") { appState.jumpPrompt(direction: -1) },
            CommandItem(category: "Terminal", title: "Jump to Next Prompt", subtitle: "Scroll to next OSC 133 command block", shortcut: "⌘↓") { appState.jumpPrompt(direction: 1) },
            CommandItem(category: "Diagnostics", title: "Open System Doctor", subtitle: "Inspect macOS PTY & shell readiness", shortcut: nil) { appState.activeSheet = .doctor },
            CommandItem(category: "Diagnostics", title: "Open Environment Inspector", subtitle: "Inspect & diff environment variables", shortcut: nil) { appState.activeSheet = .environmentInspector() },
            CommandItem(category: "Profiles", title: "Create New Custom Profile", subtitle: "Add shell or executable profile", shortcut: nil) { appState.activeSheet = .profileEditor(nil) },
            CommandItem(category: "Settings", title: "Open Settings & Appearance", subtitle: "Themes, fonts, vibrancy & behavior", shortcut: "⌘,") { appState.activeSheet = .settings },
            CommandItem(category: "App", title: "Check for Updates", subtitle: "Query GitHub Releases for a new macOS release", shortcut: nil) { appState.checkForUpdates(manual: true) },
        ]

        if let release = appState.updateStatus.availableRelease {
            items.insert(
                CommandItem(
                    category: "App",
                    title: "Update Available: Install v\(release.version) & Restart",
                    subtitle: "Download \(release.tagName) in background and relaunch",
                    shortcut: nil
                ) {
                    appState.installAvailableUpdate()
                },
                at: 0
            )
        }

        for profile in appState.profiles where profile.available {
            items.append(
                CommandItem(category: "Shell", title: "New Tab: \(profile.name)", subtitle: profile.executablePath, shortcut: nil) {
                    appState.openNewTab(profileId: profile.id)
                }
            )
            items.append(
                CommandItem(category: "Shell", title: "Split Right: \(profile.name)", subtitle: profile.executablePath, shortcut: nil) {
                    appState.splitFocusedPane(direction: .horizontal, profileId: profile.id)
                }
            )
        }

        for preset in TerminalThemePreset.allPresets {
            items.append(
                CommandItem(category: "Color Profile", title: "Apply Color Theme to Active Terminal: \(preset.label)", subtitle: preset.group.rawValue, shortcut: nil) {
                    if let pid = appState.focusedPaneId {
                        appState.setPaneTheme(pid, themeId: preset.id)
                    }
                }
            )
            items.append(
                CommandItem(category: "Color Profile", title: "New Tab with Theme: \(preset.label)", subtitle: preset.group.rawValue, shortcut: nil) {
                    appState.openNewTab(themeId: preset.id)
                }
            )
        }

        for ws in appState.workspaces {
            items.append(
                CommandItem(category: "Workspace", title: "Switch Workspace: \(ws.name)", subtitle: "\(ws.tabs.count) tab(s)", shortcut: nil) {
                    appState.selectWorkspace(ws.id)
                }
            )
        }

        if query.isEmpty { return items }
        let q = query.lowercased()
        return items.filter {
            $0.title.lowercased().contains(q)
                || $0.category.lowercased().contains(q)
                || $0.subtitle.lowercased().contains(q)
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(CosmosUI.accent)
                TextField("Type a command, color theme, profile, or workspace...", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundColor(CosmosUI.textPrimary)
                    .onSubmit {
                        runSelected()
                    }
                CosmosIconButton(systemImage: "xmark", help: "Close (Esc)", size: 10.5, boxSize: 22) {
                    dismiss()
                }
            }
            .padding(12)
            .overlay(alignment: .bottom) { Rectangle().fill(CosmosUI.border).frame(height: 1) }

            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(Array(commands.enumerated()), id: \.element.id) { idx, cmd in
                        let selected = idx == min(selectedIndex, max(0, commands.count - 1))
                        Button {
                            dismiss()
                            cmd.action()
                        } label: {
                            HStack(spacing: 10) {
                                CosmosShellBadge(cmd.category, color: CosmosUI.accent, monospaced: false)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(cmd.title)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundColor(CosmosUI.textPrimary)
                                    Text(cmd.subtitle)
                                        .font(.system(size: 10.5))
                                        .foregroundColor(CosmosUI.textMuted)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if let shortcut = cmd.shortcut {
                                    CosmosShellBadge(shortcut)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 6).fill(selected ? CosmosUI.bgActive : Color.clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
            }
        }
        .frame(width: 580, height: 430)
        .background(CosmosUI.bgSurface)
        .preferredColorScheme(.dark)
        .onChange(of: query) { _ in
            selectedIndex = 0
        }
    }

    private func runSelected() {
        let list = commands
        guard !list.isEmpty else { return }
        let idx = min(selectedIndex, list.count - 1)
        let cmd = list[idx]
        dismiss()
        cmd.action()
    }
}

// MARK: - Menu Bar Popover

public struct MenuBarPopoverView: View {
    @ObservedObject public var appState: AppState
    public let onOpenMainWindow: () -> Void

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                AppLogoView(size: 20)
                Text("tCosmos")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundColor(CosmosUI.textPrimary)
                Spacer()
                Button("Open Dashboard") {
                    onOpenMainWindow()
                }
                .buttonStyle(CosmosPrimaryButtonStyle())
            }

            Rectangle().fill(CosmosUI.border).frame(height: 1)

            Text("QUICK LAUNCH SHELL")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundColor(CosmosUI.textMuted)

            ForEach(appState.profiles.filter(\.available).prefix(6)) { profile in
                Button {
                    appState.openNewTab(profileId: profile.id)
                    onOpenMainWindow()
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
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(CosmosUI.bgElevated))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Rectangle().fill(CosmosUI.border).frame(height: 1)

            HStack {
                Text("Active Sessions: \(appState.sessions.values.filter { $0.state == .running }.count)")
                    .font(.system(size: 11))
                    .foregroundColor(CosmosUI.textSecondary)
                Spacer()
                Button("Settings") {
                    appState.activeSheet = .settings
                    onOpenMainWindow()
                }
                .buttonStyle(CosmosSecondaryButtonStyle())
                Button("Quit") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(CosmosDangerButtonStyle())
            }
        }
        .padding(14)
        .frame(width: 330)
        .background(CosmosUI.bgSurface)
        .preferredColorScheme(.dark)
    }
}
