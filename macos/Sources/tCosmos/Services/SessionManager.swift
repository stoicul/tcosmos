import CPtyBridge
import Darwin
import Foundation

@MainActor
public final class LiveTerminalSession: ObservableObject, Identifiable {
    public let id: String
    public let profile: ShellProfile
    public let plan: LaunchPlan
    public let buffer: TerminalBuffer
    public let parser: AnsiVtParser

    @Published public var state: SessionState = .created
    @Published public var pid: pid_t = -1
    @Published public var cwd: CwdState
    @Published public var title: String
    @Published public var exitCode: Int32?
    @Published public var signalNumber: Int32?
    @Published public var failureReport: LaunchFailureReport?
    @Published public var bufferRevision: UInt64 = 0
    @Published public var commandRunning: Bool = false
    @Published public var lastCommandExitCode: Int32?
    @Published public var lastCommandDurationMs: Int?
    @Published public var unreadActivity: Bool = false
    @Published public var activityLevel: Double = 0.0
    @Published public var activityKind: TabActivityKind = .idle
    @Published public var foregroundProcessSummary: String?
    @Published public var progress: TerminalProgressState?
    @Published public var listeningPorts: [UInt16] = []
    @Published public var gitStatus: GitRepoStatus?
    @Published public var subprocesses: [SubprocessInfo] = []

    private var masterFD: Int32 = -1
    private let ioQueue = DispatchQueue(label: "dev.tcosmos.pty.io", qos: .userInteractive)
    private let procInspectQueue = DispatchQueue(label: "dev.tcosmos.pty.proc", qos: .utility)
    private let writeLock = NSLock()
    private var startedAt: Date = Date()
    private var commandStartedAt: Date?
    private var lastCommandExecutedAt: Date = .distantPast
    private var oscConfirmedCwd: Bool = false
    public private(set) var serverListeningHint: Bool = false
    private var decayTimer: Timer?
    private var lastGitCheckAt: Date = .distantPast
    private var lastGitCheckedPath: String = ""
    private var gitInspectTask: Task<Void, Never>?
    private var isRefreshingSubprocesses: Bool = false
    private var ptyPlainOutput: String = ""
    private var ptyBaseOffset: Int = 0
    private var commandOutputStartOffset: Int = 0
    private var subprocessOutputOffsets: [pid_t: Int] = [:]
    private let ptyStripper = AnsiPlainTextStripper()
    private var startupExcerpt = Data()
    private var terminatedByManager = false

    public var onSessionUpdate: (() -> Void)?
    public var onOutputReceived: (() -> Void)?
    public var onFailureReport: ((LaunchFailureReport) -> Void)?
    public var allProfilesProvider: (() -> [ShellProfile])?

    public init(
        id: String = UUID().uuidString,
        profile: ShellProfile,
        plan: LaunchPlan,
        scrollbackLines: Int = 5000
    ) {
        self.id = id
        self.profile = profile
        self.plan = plan
        self.buffer = TerminalBuffer(
            cols: Int(plan.cols),
            rows: Int(plan.rows),
            maxScrollback: scrollbackLines
        )
        self.parser = AnsiVtParser()
        self.cwd = CwdState(path: plan.cwd, source: .launchDirectory)
        self.title = profile.name

        self.parser.onOscEvent = { [weak self] event in
            self?.handleOscEvent(event)
        }
        self.parser.onWriteResponse = { [weak self] data in
            self?.write(data: data)
        }
    }

    public func start(onDiagnostic: @escaping @MainActor (DiagnosticEvent) -> Void) {
        state = .starting
        startedAt = Date()

        let argvStrings = [plan.executable] + plan.arguments
        let envStrings = plan.environment.map { "\($0.key)=\($0.value)" }

        let cArgv = argvStrings.map { strdup($0) } + [nil]
        let cEnvp = envStrings.map { strdup($0) } + [nil]
        defer {
            for ptr in cArgv where ptr != nil { free(ptr) }
            for ptr in cEnvp where ptr != nil { free(ptr) }
        }

        var spawnedFD: Int32 = -1
        var spawnedPID: pid_t = -1
        var spawnErrno: Int32 = 0

        let spawnCols = UInt16(min(max(10, buffer.cols), 500))
        let spawnRows = UInt16(min(max(4, buffer.rows), 200))

        let rc = plan.executable.withCString { exePtr in
            plan.cwd.withCString { cwdPtr in
                cArgv.withUnsafeBufferPointer { argvBuf in
                    cEnvp.withUnsafeBufferPointer { envpBuf in
                        let argvConst = UnsafePointer<UnsafePointer<CChar>?>(OpaquePointer(argvBuf.baseAddress!))
                        let envpConst = UnsafePointer<UnsafePointer<CChar>?>(OpaquePointer(envpBuf.baseAddress!))
                        return tcosmos_spawn_pty(
                            exePtr,
                            argvConst,
                            envpConst,
                            cwdPtr,
                            spawnCols,
                            spawnRows,
                            &spawnedFD,
                            &spawnedPID,
                            &spawnErrno
                        )
                    }
                }
            }
        }

        guard rc == 0, spawnedFD >= 0, spawnedPID > 0 else {
            let errText = String(cString: strerror(spawnErrno))
            state = .failed
            let report = LaunchFailureReport(
                sessionId: id,
                profileId: profile.id,
                profileName: profile.name,
                shell: profile.shell,
                executable: plan.executable,
                arguments: plan.arguments,
                cwd: plan.cwd,
                envMode: plan.envMode,
                stage: .processSpawn,
                stageSummary: "POSIX PTY spawn failed: \(errText) (errno \(spawnErrno))",
                environmentFindings: plan.envDiagnostics.warnings,
                suggestedRecoveries: LaunchPlannerService.recoverySuggestions(
                    for: profile.shell,
                    currentMode: plan.envMode,
                    failedProfileId: profile.id,
                    allProfiles: allProfilesProvider?() ?? []
                )
            )
            failureReport = report
            onFailureReport?(report)
            onDiagnostic(
                DiagnosticEvent(
                    category: "SessionSpawn",
                    level: .error,
                    sessionId: id,
                    stage: .processSpawn,
                    message: report.stageSummary
                )
            )
            return
        }

        masterFD = spawnedFD
        pid = spawnedPID
        state = .running

        let liveCols = UInt16(min(max(10, buffer.cols), 500))
        let liveRows = UInt16(min(max(4, buffer.rows), 200))
        if liveCols != spawnCols || liveRows != spawnRows {
            _ = tcosmos_resize_pty(spawnedFD, liveCols, liveRows)
        }

        onDiagnostic(
            DiagnosticEvent(
                category: "SessionSpawn",
                level: .info,
                sessionId: id,
                stage: .processSpawn,
                message: "Started \(profile.name) (pid \(spawnedPID)) in \(plan.cwd)"
            )
        )

        startReadLoop(fd: spawnedFD)
        startWaitLoop(childPid: spawnedPID, onDiagnostic: onDiagnostic)
    }

    public func write(text: String) {
        guard let data = text.data(using: .utf8) else { return }
        write(data: data)
    }

    public func rerunCommand(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .newlines)
        guard !trimmed.isEmpty, state == .running else { return }
        write(text: trimmed + "\r")
    }

    public func write(data: Data) {
        guard masterFD >= 0, !data.isEmpty else { return }
        bumpActivity(byteCount: max(data.count, 24))
        let fd = masterFD
        ioQueue.async { [weak self] in
            guard let self else { return }
            self.writeLock.lock()
            defer { self.writeLock.unlock() }
            data.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return }
                var written = 0
                while written < data.count {
                    let n = Darwin.write(fd, base.advanced(by: written), data.count - written)
                    if n > 0 {
                        written += n
                    } else if errno == EINTR {
                        continue
                    } else {
                        break
                    }
                }
            }
        }
    }

    public func resize(cols: Int, rows: Int) {
        let safeCols = UInt16(min(max(10, cols), 500))
        let safeRows = UInt16(min(max(4, rows), 200))
        buffer.resize(cols: Int(safeCols), rows: Int(safeRows))
        bufferRevision = buffer.revision
        if masterFD >= 0 {
            _ = tcosmos_resize_pty(masterFD, safeCols, safeRows)
        }
    }

    public func refreshLiveCwd() {
        guard state == .running, pid > 0, !oscConfirmedCwd else { return }
        var buf = [CChar](repeating: 0, count: 4096)
        if tcosmos_proc_cwd(pid, &buf, buf.count) == 0 {
            let path = String(cString: buf)
            if !path.isEmpty && path != cwd.path {
                cwd = CwdState(path: path, source: .processInspection)
                onSessionUpdate?()
            }
        }
    }

    public func refreshForegroundProcess() {
        guard state == .running, pid > 0 else {
            if activityKind != .idle { activityKind = .idle }
            if foregroundProcessSummary != nil { foregroundProcessSummary = nil }
            return
        }
        var fgPid: pid_t = -1
        var nameBuf = [CChar](repeating: 0, count: 256)
        var cmdBuf = [CChar](repeating: 0, count: 1024)
        let rc = tcosmos_pty_foreground_process(
            masterFD,
            pid,
            &fgPid,
            &nameBuf,
            nameBuf.count,
            &cmdBuf,
            cmdBuf.count
        )
        let procName = rc == 0 ? String(cString: nameBuf) : nil
        let cmdline = rc == 0 ? String(cString: cmdBuf) : nil
        let classified = TabActivityClassifier.classify(
            processName: procName,
            cmdline: cmdline,
            title: title,
            commandRunning: commandRunning || (fgPid > 0 && fgPid != pid),
            serverListeningHint: serverListeningHint
        )
        if activityKind != classified {
            activityKind = classified
        }
        let summary: String? = {
            if classified == .idle { return nil }
            if let cmdline, !cmdline.isEmpty { return cmdline }
            if let procName, !procName.isEmpty { return procName }
            return classified.label
        }()
        if foregroundProcessSummary != summary {
            foregroundProcessSummary = summary
        }

        var portsBuf = [UInt16](repeating: 0, count: 16)
        var portsCount: Int = 0
        let prc = tcosmos_pty_listening_ports(pid, &portsBuf, portsBuf.count, &portsCount)
        let nextPorts = prc == 0 ? Array(portsBuf.prefix(portsCount)) : []
        if listeningPorts != nextPorts {
            listeningPorts = nextPorts
        }
        refreshSubprocesses()
    }

    public func refreshSubprocesses() {
        guard state == .running, pid > 0 else {
            if !subprocesses.isEmpty { subprocesses = [] }
            subprocessOutputOffsets.removeAll()
            return
        }
        guard !isRefreshingSubprocesses else { return }
        isRefreshingSubprocesses = true
        let fd = masterFD
        let shellPid = pid

        procInspectQueue.async { [weak self] in
            let maxItems = Int(TCOSMOS_MAX_SUBPROCESSES)
            var rawItems = [tcosmos_subprocess_info](
                repeating: tcosmos_subprocess_info(),
                count: maxItems
            )
            var count: Int = 0
            let rc = rawItems.withUnsafeMutableBufferPointer { buf in
                tcosmos_pty_subprocesses(fd, shellPid, buf.baseAddress, maxItems, &count)
            }
            let allDescendants: [SubprocessInfo] = rc == 0
                ? rawItems.prefix(count).map { Self.convertSubprocess($0, parentName: nil) }
                : []
            let namesByPid: [pid_t: String] = Dictionary(
                allDescendants.map { ($0.pid, $0.displayName) },
                uniquingKeysWith: { first, _ in first }
            )
            // Ignore the shell (depth 0) and the main command process (depth 1);
            // show only nested subprocesses triggered by the running command (depth >= 2).
            let collected: [SubprocessInfo] = allDescendants
                .filter { $0.depth >= 2 }
                .map { proc in
                    Self.withParentName(proc, parentName: namesByPid[proc.ppid])
                }
                .sorted { ($0.depth, $0.startTimeSec, $0.pid) < ($1.depth, $1.startTimeSec, $1.pid) }

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isRefreshingSubprocesses = false
                guard self.state == .running, self.pid == shellPid else { return }

                let now = Date()
                let totalChars = self.ptyBaseOffset + self.ptyPlainOutput.count
                let recentlyStartedCommand = now.timeIntervalSince(self.lastCommandExecutedAt) < 2.0
                let activePids = Set(collected.map(\.pid))
                self.subprocessOutputOffsets = self.subprocessOutputOffsets.filter { activePids.contains($0.key) }

                for proc in collected where self.subprocessOutputOffsets[proc.pid] == nil {
                    if recentlyStartedCommand {
                        self.subprocessOutputOffsets[proc.pid] = max(self.ptyBaseOffset, self.commandOutputStartOffset)
                    } else {
                        self.subprocessOutputOffsets[proc.pid] = totalChars
                    }
                }

                if self.subprocesses != collected {
                    self.subprocesses = collected
                }
            }
        }
    }

    public func subprocessOutputSnapshot(for process: SubprocessInfo) async -> SubprocessOutputSnapshot {
        if let redirectedPath = process.redirectedOutputPath {
            let text = await Task.detached(priority: .utility) {
                Self.readTailText(atPath: redirectedPath, maxBytes: 16384)
            }.value
            return SubprocessOutputSnapshot(
                source: .redirectedFile(path: redirectedPath),
                text: text
            )
        }

        let startOffset = subprocessOutputOffsets[process.pid] ?? (ptyBaseOffset + ptyPlainOutput.count)
        let relative = max(0, startOffset - ptyBaseOffset)
        var captured = relative < ptyPlainOutput.count
            ? String(ptyPlainOutput.dropFirst(relative))
            : ""
        captured = captured.trimmingCharacters(in: CharacterSet(charactersIn: "\r\n"))

        if process.isOutputPipedToParent {
            return SubprocessOutputSnapshot(
                source: .pipedToParent(parentLabel: process.parentDisplayLabel),
                text: captured
            )
        }

        if captured.isEmpty {
            let tail = buffer.tailPreviewLines(maxLines: 25).joined(separator: "\n")
            captured = tail.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return SubprocessOutputSnapshot(source: .sharedPtyStream, text: captured)
    }

    public func terminateSubprocess(_ targetPid: pid_t, force: Bool = false) {
        guard targetPid > 0, targetPid != pid else { return }
        _ = Darwin.kill(targetPid, force ? SIGKILL : SIGTERM)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.refreshSubprocesses()
        }
    }

    private nonisolated static func convertSubprocess(
        _ raw: tcosmos_subprocess_info,
        parentName: String?
    ) -> SubprocessInfo {
        let name = cString(from: raw.name)
        let cmdline = cString(from: raw.cmdline)
        let cwd = cString(from: raw.cwd)
        let stdoutStr = cString(from: raw.stdout_path)
        let stderrStr = cString(from: raw.stderr_path)

        let portLimit = min(Int(raw.port_count), Int(TCOSMOS_MAX_SUBPROC_PORTS))
        let ports: [UInt16] = withUnsafeBytes(of: raw.ports) { ptr in
            let typed = ptr.bindMemory(to: UInt16.self)
            return Array(typed.prefix(portLimit))
        }

        return SubprocessInfo(
            pid: raw.pid,
            ppid: raw.ppid,
            parentName: parentName,
            depth: Int(raw.depth),
            name: name,
            cmdline: cmdline,
            cwd: cwd,
            stdoutPath: stdoutStr.isEmpty ? nil : stdoutStr,
            stderrPath: stderrStr.isEmpty ? nil : stderrStr,
            stdoutIsPipe: raw.stdout_is_pipe != 0,
            stderrIsPipe: raw.stderr_is_pipe != 0,
            listeningPorts: ports,
            isForeground: raw.is_foreground != 0,
            stateCode: raw.state,
            startTimeSec: raw.start_time_sec,
            residentBytes: raw.resident_bytes,
            cpuTimeNs: raw.cpu_time_ns
        )
    }

    private nonisolated static func withParentName(_ proc: SubprocessInfo, parentName: String?) -> SubprocessInfo {
        SubprocessInfo(
            pid: proc.pid,
            ppid: proc.ppid,
            parentName: parentName,
            depth: proc.depth,
            name: proc.name,
            cmdline: proc.cmdline,
            cwd: proc.cwd,
            stdoutPath: proc.stdoutPath,
            stderrPath: proc.stderrPath,
            stdoutIsPipe: proc.stdoutIsPipe,
            stderrIsPipe: proc.stderrIsPipe,
            listeningPorts: proc.listeningPorts,
            isForeground: proc.isForeground,
            stateCode: proc.stateCode,
            startTimeSec: proc.startTimeSec,
            residentBytes: proc.residentBytes,
            cpuTimeNs: proc.cpuTimeNs
        )
    }

    private nonisolated static func cString<T>(from tuple: T) -> String {
        withUnsafeBytes(of: tuple) { rawBuf in
            let bytes = rawBuf.bindMemory(to: CChar.self)
            guard let base = bytes.baseAddress else { return "" }
            return String(cString: base)
        }
    }

    private nonisolated static func readTailText(atPath path: String, maxBytes: Int) -> String {
        guard let handle = FileHandle(forReadingAtPath: path) else {
            return ""
        }
        defer { try? handle.close() }
        let fileSize = (try? handle.seekToEnd()) ?? 0
        if fileSize == 0 { return "" }
        let start = fileSize > UInt64(maxBytes) ? fileSize - UInt64(maxBytes) : 0
        try? handle.seek(toOffset: start)
        let data = (try? handle.readToEnd()) ?? Data()
        let stripper = AnsiPlainTextStripper()
        var out = ""
        stripper.append(data, into: &out)
        if start > 0, let firstNewline = out.firstIndex(of: "\n") {
            out = String(out[out.index(after: firstNewline)...])
        }
        return out.trimmingCharacters(in: .newlines)
    }

    public func refreshGitStatus(force: Bool = false) {
        guard state == .running else { return }
        let dir = cwd.path
        guard !dir.isEmpty else { return }
        let now = Date()
        if !force && dir == lastGitCheckedPath && now.timeIntervalSince(lastGitCheckAt) < 3.5 {
            return
        }
        lastGitCheckedPath = dir
        lastGitCheckAt = now
        gitInspectTask?.cancel()
        gitInspectTask = Task { [weak self] in
            let status = await GitContextService.inspect(directory: dir)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.cwd.path == dir else { return }
                if self.gitStatus != status {
                    self.gitStatus = status
                }
            }
        }
    }

    private func recordOutputActivity(byteCount: Int, chunk: Data) {
        if byteCount > 12, let text = String(data: chunk.prefix(2048), encoding: .utf8) {
            if TabActivityClassifier.detectServerListeningHint(in: text) {
                serverListeningHint = true
            }
        }

        guard byteCount > 4 else { return }
        bumpActivity(byteCount: byteCount)
    }

    private func bumpActivity(byteCount: Int) {
        let impulse = min(1.0, log10(Double(byteCount) + 1.0) / 3.8)
        let next = min(1.0, max(activityLevel * 0.65 + impulse * 0.55, impulse))
        if abs(next - activityLevel) > 0.01 {
            activityLevel = next
        }
        if decayTimer == nil {
            decayTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let decayed = self.activityLevel * 0.80
                    if decayed < 0.02 {
                        self.activityLevel = 0.0
                        self.decayTimer?.invalidate()
                        self.decayTimer = nil
                    } else {
                        self.activityLevel = decayed
                    }
                }
            }
        }
    }

    public func close(force: Bool) {
        guard state == .running || state == .starting else { return }
        terminatedByManager = true
        state = .closing
        let sig = force ? SIGKILL : SIGHUP
        _ = tcosmos_signal_pty(masterFD, pid, sig)
        if !force {
            let targetPid = pid
            let fd = masterFD
            DispatchQueue.global().asyncAfter(deadline: .now() + 1.0) { [weak self] in
                Task { @MainActor in
                    guard let self, self.state == .closing else { return }
                    _ = tcosmos_signal_pty(fd, targetPid, SIGKILL)
                }
            }
        }
    }

    private func startReadLoop(fd: Int32) {
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            var readBuf = [UInt8](repeating: 0, count: 16384)
            while true {
                let n = Darwin.read(fd, &readBuf, readBuf.count)
                if n > 0 {
                    let chunk = Data(readBuf[0..<n])
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if self.startupExcerpt.count < 16384 {
                            let remaining = 16384 - self.startupExcerpt.count
                            self.startupExcerpt.append(chunk.prefix(remaining))
                        }
                        self.parser.feed(chunk, into: self.buffer)
                        self.bufferRevision = self.buffer.revision
                        self.appendPlainPtyOutput(chunk)
                        self.recordOutputActivity(byteCount: chunk.count, chunk: chunk)
                        self.onOutputReceived?()
                        self.onSessionUpdate?()
                    }
                } else if n < 0 && errno == EINTR {
                    continue
                } else {
                    break
                }
            }
        }
    }

    private func startWaitLoop(childPid: pid_t, onDiagnostic: @escaping @MainActor (DiagnosticEvent) -> Void) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var code: Int32 = 0
            var sig: Int32 = 0
            _ = tcosmos_wait_pid(childPid, &code, &sig)

            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.masterFD >= 0 {
                    Darwin.close(self.masterFD)
                    self.masterFD = -1
                }
                self.exitCode = code
                self.signalNumber = sig

                let elapsed = Date().timeIntervalSince(self.startedAt)
                if !self.terminatedByManager && elapsed < 4.0 && code != 0 {
                    self.state = .failed
                    let excerpt = String(decoding: self.startupExcerpt, as: UTF8.self)
                    let report = LaunchFailureReport(
                        sessionId: self.id,
                        profileId: self.profile.id,
                        profileName: self.profile.name,
                        shell: self.profile.shell,
                        executable: self.plan.executable,
                        arguments: self.plan.arguments,
                        cwd: self.plan.cwd,
                        envMode: self.plan.envMode,
                        stage: .startupExit,
                        stageSummary: "Shell exited immediately after \(String(format: "%.2f", elapsed))s with code \(code)",
                        exitCode: code,
                        signalNumber: sig,
                        startupOutput: excerpt,
                        environmentFindings: self.plan.envDiagnostics.warnings,
                        suggestedRecoveries: LaunchPlannerService.recoverySuggestions(
                            for: self.profile.shell,
                            currentMode: self.plan.envMode,
                            failedProfileId: self.profile.id,
                            allProfiles: self.allProfilesProvider?() ?? []
                        )
                    )
                    self.failureReport = report
                    self.onFailureReport?(report)
                    onDiagnostic(
                        DiagnosticEvent(
                            category: "StartupExit",
                            level: .error,
                            sessionId: self.id,
                            stage: .startupExit,
                            message: report.stageSummary
                        )
                    )
                } else {
                    self.state = .exited
                    self.activityLevel = 0.0
                    self.activityKind = .idle
                    self.serverListeningHint = false
                    self.foregroundProcessSummary = nil
                    self.progress = nil
                    self.listeningPorts = []
                    self.subprocesses = []
                    self.subprocessOutputOffsets.removeAll()
                    self.gitStatus = nil
                    self.gitInspectTask?.cancel()
                    self.decayTimer?.invalidate()
                    self.decayTimer = nil
                    onDiagnostic(
                        DiagnosticEvent(
                            category: "SessionExit",
                            level: .info,
                            sessionId: self.id,
                            stage: .teardown,
                            message: "\(self.profile.name) exited with code \(code)"
                        )
                    )
                }
                self.onSessionUpdate?()
            }
        }
    }

    private func handleOscEvent(_ event: OscEvent) {
        switch event {
        case .titleChanged(let newTitle):
            if !newTitle.isEmpty {
                title = newTitle
            }
        case .workingDirectoryChanged(let newPath):
            if !newPath.isEmpty {
                oscConfirmedCwd = true
                cwd = CwdState(path: newPath, source: .osc7)
                refreshGitStatus(force: true)
            }
        case .promptStart:
            commandRunning = false
            serverListeningHint = false
            commandStartedAt = nil
            progress = nil
            refreshForegroundProcess()
            refreshGitStatus(force: true)
        case .commandStart:
            break
        case .commandExecuted:
            commandRunning = true
            commandStartedAt = Date()
            lastCommandExecutedAt = Date()
            commandOutputStartOffset = ptyBaseOffset + ptyPlainOutput.count
            refreshForegroundProcess()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.refreshSubprocesses()
            }
        case .commandFinished(let code):
            commandRunning = false
            serverListeningHint = false
            progress = nil
            if let code {
                lastCommandExitCode = code
            }
            if let started = commandStartedAt {
                lastCommandDurationMs = max(0, Int(Date().timeIntervalSince(started) * 1000))
            }
            commandStartedAt = nil
            refreshForegroundProcess()
            refreshGitStatus(force: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.refreshSubprocesses()
            }
        case .progressChanged(let state):
            progress = (state.kind == .hidden) ? nil : state
        }
    }

    private func appendPlainPtyOutput(_ chunk: Data) {
        ptyStripper.append(chunk, into: &ptyPlainOutput)
        let maxChars = 65536
        let keepChars = 49152
        if ptyPlainOutput.count > maxChars {
            let dropCount = ptyPlainOutput.count - keepChars
            ptyPlainOutput.removeFirst(dropCount)
            ptyBaseOffset += dropCount
        }
    }
}

private final class AnsiPlainTextStripper {
    private enum State {
        case ground
        case escape
        case csi
        case osc
        case oscEscape
        case escapeIntermediate
    }

    private var state: State = .ground
    private var utf8Buffer: [UInt8] = []
    private var pendingCarriageReturn = false

    func append(_ data: Data, into output: inout String) {
        for byte in data {
            processByte(byte, into: &output)
        }
    }

    private func processByte(_ byte: UInt8, into output: inout String) {
        switch state {
        case .ground:
            if byte == 0x1B {
                flushUtf8(into: &output)
                state = .escape
            } else if byte == 0x0A { // LF
                flushUtf8(into: &output)
                pendingCarriageReturn = false
                output.append("\n")
            } else if byte == 0x0D { // CR
                flushUtf8(into: &output)
                pendingCarriageReturn = true
            } else if byte == 0x09 { // TAB
                flushUtf8(into: &output)
                prepareForPrintable(into: &output)
                output.append("\t")
            } else if byte == 0x08 || byte == 0x7F { // BS / DEL
                flushUtf8(into: &output)
                if let last = output.last, last != "\n" {
                    output.removeLast()
                }
            } else if byte < 0x20 {
                flushUtf8(into: &output)
            } else if byte < 0x80 {
                flushUtf8(into: &output)
                prepareForPrintable(into: &output)
                output.append(Character(UnicodeScalar(byte)))
            } else {
                utf8Buffer.append(byte)
                if let decoded = String(bytes: utf8Buffer, encoding: .utf8) {
                    prepareForPrintable(into: &output)
                    output.append(decoded)
                    utf8Buffer.removeAll(keepingCapacity: true)
                } else if utf8Buffer.count >= 4 {
                    utf8Buffer.removeAll(keepingCapacity: true)
                }
            }
        case .escape:
            switch byte {
            case 0x5B: state = .csi // '['
            case 0x5D: state = .osc // ']'
            case 0x28, 0x29, 0x2A, 0x2B: state = .escapeIntermediate
            default: state = .ground
            }
        case .escapeIntermediate:
            state = .ground
        case .csi:
            if byte >= 0x40 && byte <= 0x7E {
                state = .ground
            }
        case .osc:
            if byte == 0x07 {
                state = .ground
            } else if byte == 0x1B {
                state = .oscEscape
            }
        case .oscEscape:
            state = (byte == 0x5C) ? .ground : .osc
        }
    }

    private func prepareForPrintable(into output: inout String) {
        if pendingCarriageReturn {
            pendingCarriageReturn = false
            if let lastNewline = output.lastIndex(of: "\n") {
                output.removeSubrange(output.index(after: lastNewline)..<output.endIndex)
            } else {
                output.removeAll(keepingCapacity: true)
            }
        }
    }

    private func flushUtf8(into output: inout String) {
        guard !utf8Buffer.isEmpty else { return }
        if let decoded = String(bytes: utf8Buffer, encoding: .utf8) {
            prepareForPrintable(into: &output)
            output.append(decoded)
        }
        utf8Buffer.removeAll(keepingCapacity: true)
    }
}
