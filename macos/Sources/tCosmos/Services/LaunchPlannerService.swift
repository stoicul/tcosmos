import Foundation

public struct LaunchRequest: Sendable {
    public let profile: ShellProfile
    public let overrideCwd: String?
    public let overrideEnvMode: EnvironmentBaseMode?
    public let extraOverlays: [EnvOverlayOp]
    public let recoveryMode: RecoveryMode?
    public let shellIntegrationEnabled: Bool
    public let paneId: String?
    public let separateTerminalHistory: Bool
    public let cols: UInt16
    public let rows: UInt16

    public init(
        profile: ShellProfile,
        overrideCwd: String? = nil,
        overrideEnvMode: EnvironmentBaseMode? = nil,
        extraOverlays: [EnvOverlayOp] = [],
        recoveryMode: RecoveryMode? = nil,
        shellIntegrationEnabled: Bool = true,
        paneId: String? = nil,
        separateTerminalHistory: Bool = false,
        cols: UInt16 = 80,
        rows: UInt16 = 24
    ) {
        self.profile = profile
        self.overrideCwd = overrideCwd
        self.overrideEnvMode = overrideEnvMode
        self.extraOverlays = extraOverlays
        self.recoveryMode = recoveryMode
        self.shellIntegrationEnabled = shellIntegrationEnabled
        self.paneId = paneId
        self.separateTerminalHistory = separateTerminalHistory
        self.cols = cols
        self.rows = rows
    }
}

public struct LaunchPlan: Sendable {
    public let executable: String
    public let arguments: [String]
    public let cwd: String
    public let envMode: EnvironmentBaseMode
    public let environment: [String: String]
    public let cols: UInt16
    public let rows: UInt16
    public let warnings: [String]
    public let envDiagnostics: EnvironmentDiagnosticReport
}

public enum LaunchPlanError: Error, LocalizedError, Sendable {
    case executableNotFound(String)
    case executableNotAbsolute(String)

    public var errorDescription: String? {
        switch self {
        case .executableNotFound(let path):
            return "Shell executable not found or not executable: \(path)"
        case .executableNotAbsolute(let path):
            return "Shell executable path must be absolute: \(path)"
        }
    }
}

public enum LaunchPlannerService {
    public static func noProfileArguments(for shell: ShellKind) -> [String] {
        switch shell {
        case .zsh:
            return ["--no-rcs", "-i"]
        case .bash:
            return ["--noprofile", "--norc", "-i"]
        case .fish:
            return ["--no-config", "-i"]
        case .pwsh:
            return ["-NoProfile", "-NoLogo"]
        case .sh, .custom:
            return ["-i"]
        }
    }

    public static func recoverySuggestions(
        for shell: ShellKind,
        currentMode: EnvironmentBaseMode,
        failedProfileId: String? = nil,
        allProfiles: [ShellProfile] = []
    ) -> [RecoverySuggestion] {
        var list: [RecoverySuggestion] = [
            RecoverySuggestion(
                label: "Retry Original",
                description: "Re-run the profile with its configured arguments and environment.",
                mode: .retryOriginal
            ),
            RecoverySuggestion(
                label: "Launch Without Profile RC",
                description: "Start \(shell.displayName) skipping rc/profile startup scripts (\(noProfileArguments(for: shell).joined(separator: " "))).",
                mode: .noProfile
            ),
        ]

        if currentMode != .fresh {
            list.append(
                RecoverySuggestion(
                    label: "Fresh Login Environment",
                    description: "Start with a clean baseline environment (HOME, USER, SHELL, standard macOS PATH).",
                    mode: .freshEnvironment
                )
            )
        }
        if currentMode != .minimal {
            list.append(
                RecoverySuggestion(
                    label: "Minimal Diagnostic Environment",
                    description: "Start with only minimal POSIX variables and /usr/bin:/bin:/usr/sbin:/sbin.",
                    mode: .minimalEnvironment
                )
            )
        }
        list.append(
            RecoverySuggestion(
                label: "Minimal System PATH",
                description: "Keep inherited environment but reset PATH to /usr/bin:/bin:/usr/sbin:/sbin.",
                mode: .minimalPath
            )
        )

        if let alt = allProfiles.first(where: {
            $0.available && $0.id != failedProfileId && $0.shell != shell
        }) {
            list.append(
                RecoverySuggestion(
                    label: "Open \(alt.name) Instead",
                    description: "Launch \(alt.name) as a separate shell (\(alt.shell.syntaxHint)).",
                    mode: .alternateProfile(profileId: alt.id)
                )
            )
        }
        return list
    }

    public static func buildPlan(request: LaunchRequest) throws -> LaunchPlan {
        let exe = request.profile.executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard exe.hasPrefix("/") else {
            throw LaunchPlanError.executableNotAbsolute(exe)
        }
        guard FileManager.default.isExecutableFile(atPath: exe) else {
            throw LaunchPlanError.executableNotFound(exe)
        }

        let userInfo = ShellDiscoveryService.currentUserInfo()
        var warnings: [String] = []

        // Resolve CWD with safe fallback to user home directory.
        let requestedCwd = request.overrideCwd ?? request.profile.defaultCwd ?? userInfo.homeDirectory
        let expandedCwd = (requestedCwd as NSString).expandingTildeInPath
        var isDir: ObjCBool = false
        let resolvedCwd: String
        if FileManager.default.fileExists(atPath: expandedCwd, isDirectory: &isDir), isDir.boolValue {
            resolvedCwd = expandedCwd
        } else {
            resolvedCwd = userInfo.homeDirectory
            warnings.append("Requested directory '\(requestedCwd)' was unavailable; fell back to '\(userInfo.homeDirectory)'.")
        }

        // Resolve environment mode & recovery overrides.
        var envMode = request.overrideEnvMode ?? request.profile.envMode
        var overlays = request.profile.envOverlays + request.extraOverlays
        var args = request.profile.args

        if let recovery = request.recoveryMode {
            switch recovery {
            case .retryOriginal, .alternateProfile:
                break
            case .noProfile:
                args = noProfileArguments(for: request.profile.shell)
            case .freshEnvironment:
                envMode = .fresh
            case .minimalEnvironment:
                envMode = .minimal
            case .minimalPath:
                overlays.append(.set(name: "PATH", value: "/usr/bin:/bin:/usr/sbin:/sbin"))
            }
        }

        var env = EnvironmentService.applyOverlays(
            base: EnvironmentService.captureBaseEnvironment(mode: envMode, userInfo: userInfo),
            overlays: overlays
        )
        env["PWD"] = resolvedCwd
        env["TERM"] = env["TERM"] ?? "xterm-256color"
        env["COLORTERM"] = env["COLORTERM"] ?? "truecolor"
        env["TERM_PROGRAM"] = "tCosmos"

        // Non-intrusive per-terminal history isolation (when enabled and paneId is supplied).
        if request.separateTerminalHistory,
           let paneId = request.paneId,
           !paneId.isEmpty,
           request.recoveryMode == nil {
            ShellIntegrationService.applyIsolatedHistory(
                paneId: paneId,
                shell: request.profile.shell,
                environment: &env
            )
        } else {
            env.removeValue(forKey: "TCOSMOS_HISTFILE")
            env.removeValue(forKey: "TCOSMOS_FISH_HISTORY")
        }

        // Non-intrusive shell integration (never modifies user dotfiles; skipped during recovery).
        if request.shellIntegrationEnabled && request.recoveryMode == nil {
            ShellIntegrationService.applyNonIntrusiveIntegration(
                shell: request.profile.shell,
                arguments: &args,
                environment: &env
            )
        }

        let diagnostics = EnvironmentService.inspect(mode: envMode, overlays: overlays)

        return LaunchPlan(
            executable: exe,
            arguments: args,
            cwd: resolvedCwd,
            envMode: envMode,
            environment: env,
            cols: max(20, request.cols),
            rows: max(5, request.rows),
            warnings: warnings,
            envDiagnostics: diagnostics
        )
    }
}
