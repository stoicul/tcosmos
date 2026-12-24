import AppKit
import SwiftUI

/// Top-right floating bubbles for nested subprocesses triggered by the running command
/// that expand like a lens into a live command and output inspector when clicked.
public struct SubprocessLensOverlay: View {
    @ObservedObject public var session: LiveTerminalSession
    public let accentColor: Color
    public let containerSize: CGSize
    public var topPadding: CGFloat = 8

    @Namespace private var lensNamespace
    @State private var expandedPid: pid_t?
    @State private var pinnedExitedProcess: SubprocessInfo?
    @State private var outputSnapshot: SubprocessOutputSnapshot?
    @State private var copiedCommand: Bool = false
    @State private var copiedOutput: Bool = false
    @State private var now: Date = Date()

    public init(
        session: LiveTerminalSession,
        accentColor: Color,
        containerSize: CGSize,
        topPadding: CGFloat = 8
    ) {
        self.session = session
        self.accentColor = accentColor
        self.containerSize = containerSize
        self.topPadding = topPadding
    }

    private var activeProcess: SubprocessInfo? {
        guard let expandedPid else { return nil }
        return session.subprocesses.first(where: { $0.pid == expandedPid }) ?? pinnedExitedProcess
    }

    private var activeProcessExited: Bool {
        guard let expandedPid else { return false }
        return !session.subprocesses.contains(where: { $0.pid == expandedPid })
    }

    public var body: some View {
        Group {
            if session.state == .running, (!session.subprocesses.isEmpty || activeProcess != nil) {
                ZStack(alignment: .topTrailing) {
                    if let process = activeProcess {
                        expandedLensCard(for: process, exited: activeProcessExited, containerSize: containerSize)
                            .transition(
                                .scale(scale: 0.22, anchor: .topTrailing)
                                    .combined(with: .opacity)
                            )
                    } else {
                        bubbleStrip(
                            maxHeight: max(100, containerSize.height - topPadding - 14)
                        )
                    }
                }
                .padding(.trailing, 14)
                .padding(.top, topPadding)
            }
        }
        .onChange(of: session.subprocesses) { next in
            if let expandedPid {
                if let match = next.first(where: { $0.pid == expandedPid }) {
                    pinnedExitedProcess = match
                }
                refreshOutput()
            }
        }
        .onChange(of: session.bufferRevision) { _ in
            if expandedPid != nil {
                refreshOutput()
            }
        }
        .onChange(of: session.state) { newState in
            if newState != .running {
                collapseLens()
            }
        }
        .task(id: expandedPid) {
            guard expandedPid != nil else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, expandedPid != nil else { break }
                now = Date()
                refreshOutput()
            }
        }
        .onDisappear {
            if session.isSubprocessLensExpanded {
                session.isSubprocessLensExpanded = false
            }
        }
    }

    private func bubbleStrip(maxHeight: CGFloat) -> some View {
        let column = VStack(alignment: .trailing, spacing: 6) {
            ForEach(session.subprocesses) { proc in
                SubprocessBubbleChip(
                    process: proc,
                    accentColor: accentColor
                ) {
                    expandLens(for: proc)
                }
                .matchedGeometryEffect(id: "subprocess-lens-\(proc.pid)", in: lensNamespace)
                .transition(
                    .scale(scale: 0.6, anchor: .topTrailing)
                        .combined(with: .opacity)
                )
            }
        }
        .padding(.horizontal, 2)

        return ViewThatFits(in: .vertical) {
            column
            ScrollView(.vertical, showsIndicators: false) {
                column
            }
            .fixedSize(horizontal: true, vertical: false)
            .frame(maxHeight: maxHeight, alignment: .topTrailing)
        }
    }

    @ViewBuilder
    private func expandedLensCard(
        for process: SubprocessInfo,
        exited: Bool,
        containerSize: CGSize
    ) -> some View {
        let cardWidth = min(460, max(260, containerSize.width - 24))
        let cardHeight = min(305, max(190, containerSize.height - 28))
        let dotColor = statusColor(for: process, exited: exited)

        VStack(alignment: .leading, spacing: 8) {
            // Lens Header
            HStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(dotColor.opacity(0.24))
                        .frame(width: 14, height: 14)
                    Circle()
                        .fill(dotColor)
                        .frame(width: 7, height: 7)
                }

                Text(process.displayName)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(CosmosUI.textPrimary)
                    .lineLimit(1)

                CosmosShellBadge("PID \(process.pid)", color: CosmosUI.textSecondary)

                if let parentName = process.parentName, !parentName.isEmpty {
                    CosmosShellBadge("from \(parentName)", color: accentColor, monospaced: false)
                        .cosmosTooltip("Spawned by \(process.parentDisplayLabel)")
                }

                CosmosShellBadge(
                    exited ? "Exited" : process.stateLabel,
                    color: exited ? CosmosUI.danger : dotColor,
                    monospaced: false
                )

                Spacer(minLength: 4)

                if !exited {
                    CosmosIconButton(
                        systemImage: "stop.circle",
                        help: "Send SIGTERM to PID \(process.pid)",
                        size: 12,
                        boxSize: 22,
                        tint: CosmosUI.danger
                    ) {
                        session.terminateSubprocess(process.pid)
                    }
                }

                CosmosIconButton(
                    systemImage: "arrow.down.right.and.arrow.up.left",
                    help: "Minimize Lens",
                    size: 11,
                    boxSize: 22
                ) {
                    collapseLens()
                }
            }

            // Live metrics & ports row
            HStack(spacing: 6) {
                Label(process.uptimeDescription(at: now), systemImage: "clock")
                Text("·")
                Label(process.formattedMemory, systemImage: "memorychip")
                Text("·")
                Label("CPU \(process.formattedCpuTime)", systemImage: "cpu")

                if !process.listeningPorts.isEmpty {
                    ForEach(process.listeningPorts.prefix(3), id: \.self) { port in
                        CosmosShellBadge(":\(port)", color: CosmosUI.success)
                    }
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundColor(CosmosUI.textSecondary)
            .lineLimit(1)

            // Switcher strip when other subprocesses are active
            if session.subprocesses.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(session.subprocesses) { peer in
                            let selected = peer.pid == process.pid
                            Button {
                                expandLens(for: peer)
                            } label: {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(statusColor(for: peer, exited: false))
                                        .frame(width: 5, height: 5)
                                    Text(peer.displayName)
                                        .font(.system(size: 10, weight: selected ? .semibold : .medium))
                                        .foregroundColor(selected ? CosmosUI.textPrimary : CosmosUI.textSecondary)
                                    Text("\(peer.pid)")
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundColor(CosmosUI.textMuted)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule()
                                        .fill(selected ? accentColor.opacity(0.20) : CosmosUI.bgRoot.opacity(0.65))
                                )
                                .overlay(
                                    Capsule()
                                        .stroke(selected ? accentColor.opacity(0.65) : CosmosUI.border, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // Command & working directory
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("COMMAND")
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(0.6)
                        .foregroundColor(CosmosUI.textMuted)
                    if !process.cwd.isEmpty {
                        Text(URL(fileURLWithPath: process.cwd).lastPathComponent)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundColor(CosmosUI.textSecondary)
                            .lineLimit(1)
                            .cosmosTooltip(process.cwd)
                    }
                    Spacer()
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(process.displayCommand, forType: .string)
                        copiedCommand = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                            copiedCommand = false
                        }
                    } label: {
                        Label(copiedCommand ? "Copied" : "Copy", systemImage: copiedCommand ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 9.5, weight: .medium))
                    }
                    .buttonStyle(CosmosSecondaryButtonStyle())
                }

                Text(process.displayCommand)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(CosmosUI.textPrimary)
                    .lineLimit(2)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(CosmosUI.bgRoot.opacity(0.88)))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(CosmosUI.border, lineWidth: 1))
            }

            // Output viewport
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("OUTPUT")
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(0.6)
                        .foregroundColor(CosmosUI.textMuted)

                    if let snapshot = outputSnapshot {
                        CosmosShellBadge(
                            snapshot.sourceBadge,
                            color: {
                                switch snapshot.source {
                                case .redirectedFile: return CosmosUI.success
                                case .pipedToParent: return CosmosUI.warning
                                case .sharedPtyStream: return accentColor
                                }
                            }(),
                            monospaced: false
                        )
                        .cosmosTooltip(
                            {
                                switch snapshot.source {
                                case .redirectedFile(let path):
                                    return "Tailing redirected file: \(path)"
                                case .pipedToParent(let parentLabel):
                                    return "Child stdout/stderr is piped directly to \(parentLabel); parent PTY activity is shown below"
                                case .sharedPtyStream:
                                    return "Terminal processes share one POSIX PTY stream unless redirected to a file"
                                }
                            }()
                        )
                    }

                    Spacer()

                    if let text = outputSnapshot?.text, !text.isEmpty {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(text, forType: .string)
                            copiedOutput = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                                copiedOutput = false
                            }
                        } label: {
                            Label(copiedOutput ? "Copied" : "Copy", systemImage: copiedOutput ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 9.5, weight: .medium))
                        }
                        .buttonStyle(CosmosSecondaryButtonStyle())
                    }
                }

                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 0) {
                            let bodyText = outputSnapshot?.text ?? ""
                            if bodyText.isEmpty {
                                Text(emptyOutputPlaceholder(for: process, exited: exited))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(CosmosUI.textMuted)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                            } else {
                                Text(bodyText)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(CosmosUI.textPrimary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                            }
                            Color.clear
                                .frame(height: 1)
                                .id("subprocess-output-bottom")
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 6).fill(CosmosUI.bgRoot.opacity(0.92)))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(CosmosUI.border, lineWidth: 1))
                    .onChange(of: outputSnapshot?.text) { _ in
                        proxy.scrollTo("subprocess-output-bottom", anchor: .bottom)
                    }
                    .onAppear {
                        proxy.scrollTo("subprocess-output-bottom", anchor: .bottom)
                    }
                }
            }
        }
        .padding(10)
        .frame(width: cardWidth, height: cardHeight)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(CosmosUI.bgElevated.opacity(0.96))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(
                    LinearGradient(
                        colors: [accentColor.opacity(0.75), CosmosUI.borderStrong],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.2
                )
        )
        .shadow(color: Color.black.opacity(0.55), radius: 18, y: 6)
        .matchedGeometryEffect(id: "subprocess-lens-\(process.pid)", in: lensNamespace)
    }

    private func expandLens(for process: SubprocessInfo) {
        session.isSubprocessLensExpanded = true
        withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
            expandedPid = process.pid
            pinnedExitedProcess = process
            now = Date()
        }
        session.refreshSubprocesses()
        refreshOutput()
    }

    private func collapseLens() {
        session.isSubprocessLensExpanded = false
        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            expandedPid = nil
            pinnedExitedProcess = nil
            outputSnapshot = nil
        }
    }

    private func refreshOutput() {
        guard let target = activeProcess else { return }
        Task {
            let snapshot = await session.subprocessOutputSnapshot(for: target)
            await MainActor.run {
                if self.expandedPid == target.pid {
                    self.outputSnapshot = snapshot
                }
            }
        }
    }

    private func emptyOutputPlaceholder(for process: SubprocessInfo, exited: Bool) -> String {
        if exited {
            return "No output captured for this subprocess."
        }
        if process.isOutputPipedToParent {
            return "Stdout/stderr is piped privately to \(process.parentDisplayLabel)."
        }
        return "Waiting for output..."
    }

    private func statusColor(for process: SubprocessInfo, exited: Bool) -> Color {
        if exited || process.stateCode == 4 {
            return CosmosUI.danger
        }
        if !process.listeningPorts.isEmpty {
            return CosmosUI.success
        }
        return process.isForeground ? accentColor : CosmosUI.warning
    }
}

private struct SubprocessBubbleChip: View {
    let process: SubprocessInfo
    let accentColor: Color
    let onTap: () -> Void

    @State private var isHovered = false

    private var dotColor: Color {
        if process.stateCode == 4 { return CosmosUI.danger }
        if !process.listeningPorts.isEmpty { return CosmosUI.success }
        return process.isForeground ? accentColor : CosmosUI.warning
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 5) {
                ZStack {
                    Circle()
                        .fill(dotColor.opacity(isHovered ? 0.38 : 0.24))
                        .frame(width: 12, height: 12)
                    if process.depth > 1 {
                        Circle()
                            .stroke(dotColor.opacity(0.65), lineWidth: 1)
                            .frame(width: 10, height: 10)
                    }
                    Circle()
                        .fill(dotColor)
                        .frame(width: 5.5, height: 5.5)
                }

                if process.depth > 2 {
                    Text("↳")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(CosmosUI.textMuted)
                }

                Text(process.displayName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(CosmosUI.textPrimary)
                    .lineLimit(1)

                if let port = process.listeningPorts.first {
                    Text(":\(port)")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(CosmosUI.success)
                } else if isHovered {
                    Text("\(process.pid)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundColor(CosmosUI.textMuted)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill((isHovered ? CosmosUI.bgHover : CosmosUI.bgElevated).opacity(0.92))
            )
            .overlay(
                Capsule()
                    .stroke(isHovered ? dotColor.opacity(0.75) : CosmosUI.borderStrong, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.38), radius: 8, y: 2)
        }
        .buttonStyle(.plain)
        .scaleEffect(isHovered ? 1.04 : 1.0)
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .onHover { hovering in
            isHovered = hovering
        }
        .cosmosTooltip("Inspect \(process.displayName) (PID \(process.pid), from \(process.parentDisplayLabel)): \(process.displayCommand)")
    }
}
