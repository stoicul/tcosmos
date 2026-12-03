import Foundation

public enum ShellKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case zsh
    case bash
    case fish
    case pwsh
    case sh
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .zsh: return "Zsh"
        case .bash: return "Bash"
        case .fish: return "Fish"
        case .pwsh: return "PowerShell"
        case .sh: return "POSIX sh"
        case .custom: return "Custom"
        }
    }

    public var badge: String {
        switch self {
        case .zsh: return "ZSH"
        case .bash: return "BASH"
        case .fish: return "FISH"
        case .pwsh: return "PWSH"
        case .sh: return "SH"
        case .custom: return "BIN"
        }
    }

    public var syntaxHint: String {
        switch self {
        case .zsh:
            return "Zsh (macOS default): globbing, ~/.zshrc, Homebrew paths (/opt/homebrew/bin)"
        case .bash:
            return "Bash: GNU/POSIX Bourne-Again Shell (~/.bash_profile, ~/.bashrc)"
        case .fish:
            return "Fish: Friendly Interactive Shell (~/.config/fish/config.fish)"
        case .pwsh:
            return "PowerShell 7: cross-platform object pipeline (`Get-ChildItem`, `pwsh`)"
        case .sh:
            return "POSIX sh: minimal strict Bourne shell semantics"
        case .custom:
            return "Custom executable launched directly with explicit arguments"
        }
    }
}

public enum EnvironmentBaseMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case inherit
    case fresh
    case minimal

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .inherit: return "Inherit"
        case .fresh: return "Fresh"
        case .minimal: return "Minimal"
        }
    }

    public var summary: String {
        switch self {
        case .inherit: return "Preserves your current environment variables unchanged"
        case .fresh: return "Clean login-style baseline (HOME, USER, LOGNAME, SHELL, TERM, standard PATH)"
        case .minimal: return "Diagnostic baseline with only core POSIX variables and system PATH"
        }
    }
}

public enum EnvOverlayOp: Codable, Equatable, Hashable, Identifiable, Sendable {
    case set(id: UUID = UUID(), name: String, value: String)
    case remove(id: UUID = UUID(), name: String)
    case prependPath(id: UUID = UUID(), name: String, entry: String)
    case appendPath(id: UUID = UUID(), name: String, entry: String)

    public var id: UUID {
        switch self {
        case .set(let id, _, _),
             .remove(let id, _),
             .prependPath(let id, _, _),
             .appendPath(let id, _, _):
            return id
        }
    }

    public var opLabel: String {
        switch self {
        case .set(_, let name, let value): return "SET \(name)=\(value)"
        case .remove(_, let name): return "UNSET \(name)"
        case .prependPath(_, let name, let entry): return "PREPEND \(name): \(entry)"
        case .appendPath(_, let name, let entry): return "APPEND \(name): \(entry)"
        }
    }
}

public enum RecoveryMode: Equatable, Hashable, Sendable {
    case retryOriginal
    case noProfile
    case freshEnvironment
    case minimalEnvironment
    case minimalPath
}

public enum ClosePolicy: String, Codable, CaseIterable, Identifiable, Sendable {
    case confirmIfActive
    case alwaysConfirm
    case neverConfirm

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .confirmIfActive: return "Confirm if running"
        case .alwaysConfirm: return "Always confirm"
        case .neverConfirm: return "Never confirm"
        }
    }
}

public enum SessionState: String, Codable, Sendable {
    case created
    case validating
    case starting
    case running
    case closing
    case exited
    case failed
}

public enum LaunchStage: String, Codable, Sendable {
    case validation
    case executableResolution
    case workingDirectoryValidation
    case environmentPreparation
    case ptyCreation
    case processSpawn
    case startupExit
    case runtimeIo
    case teardown
}

public enum CwdSource: String, Codable, Sendable {
    case launchDirectory
    case osc7
    case osc133
    case processInspection
    case profileDefault
}

public struct CwdState: Codable, Equatable, Sendable {
    public var path: String
    public var source: CwdSource
    public var updatedAt: Date

    public init(path: String, source: CwdSource, updatedAt: Date = Date()) {
        self.path = path
        self.source = source
        self.updatedAt = updatedAt
    }
}

public struct ShellProfile: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var shell: ShellKind
    public var executablePath: String
    public var args: [String]
    public var defaultCwd: String?
    public var envMode: EnvironmentBaseMode
    public var envOverlays: [EnvOverlayOp]
    public var themeId: String
    public var closePolicy: ClosePolicy
    public var isBuiltin: Bool
    public var available: Bool
    public var version: String?
    public var unavailableReason: String?

    public init(
        id: String,
        name: String,
        shell: ShellKind,
        executablePath: String,
        args: [String] = ["-l"],
        defaultCwd: String? = nil,
        envMode: EnvironmentBaseMode = .inherit,
        envOverlays: [EnvOverlayOp] = [],
        themeId: String = "cosmos-dark",
        closePolicy: ClosePolicy = .confirmIfActive,
        isBuiltin: Bool = false,
        available: Bool = true,
        version: String? = nil,
        unavailableReason: String? = nil
    ) {
        self.id = id
        self.name = name
        self.shell = shell
        self.executablePath = executablePath
        self.args = args
        self.defaultCwd = defaultCwd
        self.envMode = envMode
        self.envOverlays = envOverlays
        self.themeId = themeId
        self.closePolicy = closePolicy
        self.isBuiltin = isBuiltin
        self.available = available
        self.version = version
        self.unavailableReason = unavailableReason
    }
}

public enum SplitDirection: String, Codable, Sendable {
    case horizontal
    case vertical
}

public struct TerminalPaneConfig: Codable, Equatable, Sendable {
    public var paneId: String
    public var profileId: String
    public var title: String?
    public var cwd: String?
    public var themeId: String?

    public init(
        paneId: String = UUID().uuidString,
        profileId: String,
        title: String? = nil,
        cwd: String? = nil,
        themeId: String? = nil
    ) {
        self.paneId = paneId
        self.profileId = profileId
        self.title = title
        self.cwd = cwd
        self.themeId = themeId
    }
}

public indirect enum LayoutNode: Codable, Equatable, Sendable {
    case terminal(TerminalPaneConfig)
    case split(
        splitId: String,
        direction: SplitDirection,
        ratio: Double,
        first: LayoutNode,
        second: LayoutNode
    )

    public var allPaneIds: [String] {
        switch self {
        case .terminal(let config):
            return [config.paneId]
        case .split(_, _, _, let first, let second):
            return first.allPaneIds + second.allPaneIds
        }
    }

    public func findPane(_ paneId: String) -> TerminalPaneConfig? {
        switch self {
        case .terminal(let config):
            return config.paneId == paneId ? config : nil
        case .split(_, _, _, let first, let second):
            return first.findPane(paneId) ?? second.findPane(paneId)
        }
    }

    public func splitting(
        paneId: String,
        direction: SplitDirection,
        newPane: TerminalPaneConfig
    ) -> LayoutNode {
        switch self {
        case .terminal(let config):
            guard config.paneId == paneId else { return self }
            return .split(
                splitId: UUID().uuidString,
                direction: direction,
                ratio: 0.5,
                first: .terminal(config),
                second: .terminal(newPane)
            )
        case .split(let splitId, let dir, let ratio, let first, let second):
            return .split(
                splitId: splitId,
                direction: dir,
                ratio: ratio,
                first: first.splitting(paneId: paneId, direction: direction, newPane: newPane),
                second: second.splitting(paneId: paneId, direction: direction, newPane: newPane)
            )
        }
    }

    public func removing(paneId: String) -> LayoutNode? {
        switch self {
        case .terminal(let config):
            return config.paneId == paneId ? nil : self
        case .split(let splitId, let dir, let ratio, let first, let second):
            let newFirst = first.removing(paneId: paneId)
            let newSecond = second.removing(paneId: paneId)
            switch (newFirst, newSecond) {
            case (nil, nil):
                return nil
            case (nil, let right?):
                return right
            case (let left?, nil):
                return left
            case (let left?, let right?):
                return .split(splitId: splitId, direction: dir, ratio: ratio, first: left, second: right)
            }
        }
    }

    public func updatingRatio(splitId: String, ratio: Double) -> LayoutNode {
        let clamped = min(max(ratio, 0.15), 0.85)
        switch self {
        case .terminal:
            return self
        case .split(let id, let dir, let existing, let first, let second):
            if id == splitId {
                return .split(splitId: id, direction: dir, ratio: clamped, first: first, second: second)
            }
            return .split(
                splitId: id,
                direction: dir,
                ratio: existing,
                first: first.updatingRatio(splitId: splitId, ratio: clamped),
                second: second.updatingRatio(splitId: splitId, ratio: clamped)
            )
        }
    }

    public func updatingPane(_ paneId: String, transform: (inout TerminalPaneConfig) -> Void) -> LayoutNode {
        switch self {
        case .terminal(var config):
            if config.paneId == paneId {
                transform(&config)
            }
            return .terminal(config)
        case .split(let splitId, let dir, let ratio, let first, let second):
            return .split(
                splitId: splitId,
                direction: dir,
                ratio: ratio,
                first: first.updatingPane(paneId, transform: transform),
                second: second.updatingPane(paneId, transform: transform)
            )
        }
    }
}

public struct WorkspaceTab: Codable, Identifiable, Equatable, Sendable {
    public var tabId: String
    public var title: String
    public var customTitle: Bool
    public var colorHex: String?
    public var pinned: Bool
    public var layout: LayoutNode

    public var id: String { tabId }

    public init(
        tabId: String = UUID().uuidString,
        title: String,
        customTitle: Bool = false,
        colorHex: String? = nil,
        pinned: Bool = false,
        layout: LayoutNode
    ) {
        self.tabId = tabId
        self.title = title
        self.customTitle = customTitle
        self.colorHex = colorHex
        self.pinned = pinned
        self.layout = layout
    }
}

public struct Workspace: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var defaultCwd: String?
    public var defaultProfileId: String?
    public var tabs: [WorkspaceTab]
    public var activeTabId: String?
    public var updatedAt: Date

    public init(
        id: String = UUID().uuidString,
        name: String,
        defaultCwd: String? = nil,
        defaultProfileId: String? = nil,
        tabs: [WorkspaceTab] = [],
        activeTabId: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.defaultCwd = defaultCwd
        self.defaultProfileId = defaultProfileId
        self.tabs = tabs
        self.activeTabId = activeTabId
        self.updatedAt = updatedAt
    }
}

public struct WorkspacesDocument: Codable, Sendable {
    public var schemaVersion: Int
    public var activeWorkspaceId: String?
    public var workspaces: [Workspace]

    public init(
        schemaVersion: Int = 1,
        activeWorkspaceId: String? = nil,
        workspaces: [Workspace] = []
    ) {
        self.schemaVersion = schemaVersion
        self.activeWorkspaceId = activeWorkspaceId
        self.workspaces = workspaces
    }
}

public struct ProfilesDocument: Codable, Sendable {
    public var schemaVersion: Int
    public var customProfiles: [ShellProfile]
    public var hiddenBuiltinIds: [String]
    public var defaultProfileId: String?

    public init(
        schemaVersion: Int = 1,
        customProfiles: [ShellProfile] = [],
        hiddenBuiltinIds: [String] = [],
        defaultProfileId: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.customProfiles = customProfiles
        self.hiddenBuiltinIds = hiddenBuiltinIds
        self.defaultProfileId = defaultProfileId
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var themeId: String
    public var fontFamily: String
    public var fontSize: Double
    public var lineHeight: Double
    public var scrollbackLines: Int
    public var copyOnSelect: Bool
    public var confirmMultilinePaste: Bool
    public var optionAsMeta: Bool
    public var restoreWorkspaceOnStart: Bool
    public var showSidebar: Bool
    public var showShellSyntaxHints: Bool
    public var showMenuBarItem: Bool
    public var translucentWindow: Bool
    public var terminalOpacity: Double
    public var defaultClosePolicy: ClosePolicy

    public init(
        schemaVersion: Int = 1,
        themeId: String = "cosmos-dark",
        fontFamily: String = "SF Mono",
        fontSize: Double = 13,
        lineHeight: Double = 1.25,
        scrollbackLines: Int = 5000,
        copyOnSelect: Bool = false,
        confirmMultilinePaste: Bool = true,
        optionAsMeta: Bool = true,
        restoreWorkspaceOnStart: Bool = true,
        showSidebar: Bool = true,
        showShellSyntaxHints: Bool = true,
        showMenuBarItem: Bool = true,
        translucentWindow: Bool = true,
        terminalOpacity: Double = 0.92,
        defaultClosePolicy: ClosePolicy = .confirmIfActive
    ) {
        self.schemaVersion = schemaVersion
        self.themeId = themeId
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.lineHeight = lineHeight
        self.scrollbackLines = scrollbackLines
        self.copyOnSelect = copyOnSelect
        self.confirmMultilinePaste = confirmMultilinePaste
        self.optionAsMeta = optionAsMeta
        self.restoreWorkspaceOnStart = restoreWorkspaceOnStart
        self.showSidebar = showSidebar
        self.showShellSyntaxHints = showShellSyntaxHints
        self.showMenuBarItem = showMenuBarItem
        self.translucentWindow = translucentWindow
        self.terminalOpacity = terminalOpacity
        self.defaultClosePolicy = defaultClosePolicy
    }
}
