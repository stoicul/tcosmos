import AppKit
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

    public var defaultAccentHex: String {
        switch self {
        case .zsh: return "#38BDF8"
        case .bash: return "#F97316"
        case .fish: return "#4ADE80"
        case .pwsh: return "#3B82F6"
        case .sh: return "#94A3B8"
        case .custom: return "#A855F7"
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
            return "PowerShell 7: cross-platform object pipeline (Get-ChildItem, pwsh)"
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
    case alternateProfile(profileId: String)
}

public enum ClosePolicy: String, Codable, CaseIterable, Identifiable, Sendable {
    case confirmIfActive
    case alwaysConfirm
    case neverConfirm

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .confirmIfActive: return "Confirm when closing active session"
        case .alwaysConfirm: return "Always confirm"
        case .neverConfirm: return "Close without confirmation"
        }
    }
}

public enum BackdropEffect: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case underWindow
    case hudGlass
    case sidebar
    case popover

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .none: return "None (Clear / Solid)"
        case .underWindow: return "Frosted Glass (Under Window)"
        case .hudGlass: return "HUD Vibrancy (Dark Translucent)"
        case .sidebar: return "Wallpaper-Tinted (Sidebar)"
        case .popover: return "Popover Glass"
        }
    }

    public var nsMaterial: NSVisualEffectView.Material? {
        switch self {
        case .none: return nil
        case .underWindow: return .underWindowBackground
        case .hudGlass: return .hudWindow
        case .sidebar: return .sidebar
        case .popover: return .popover
        }
    }
}

public enum AmbientEffect: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case snowfall

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .none: return "None"
        case .snowfall: return "Snowfall"
        }
    }
}

public enum CursorStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case block
    case bar
    case underline

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .block: return "Block"
        case .bar: return "Bar"
        case .underline: return "Underline"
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
    public var accentColorHex: String?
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
        themeId: String = "default",
        accentColorHex: String? = nil,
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
        self.accentColorHex = accentColorHex
        self.closePolicy = closePolicy
        self.isBuiltin = isBuiltin
        self.available = available
        self.version = version
        self.unavailableReason = unavailableReason
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, shell, executablePath, args, defaultCwd
        case envMode, envOverlays, themeId, accentColorHex, closePolicy
        case isBuiltin, available, version, unavailableReason
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        shell = try c.decode(ShellKind.self, forKey: .shell)
        executablePath = try c.decode(String.self, forKey: .executablePath)
        args = try c.decodeIfPresent([String].self, forKey: .args) ?? ["-l"]
        defaultCwd = try c.decodeIfPresent(String.self, forKey: .defaultCwd)
        envMode = try c.decodeIfPresent(EnvironmentBaseMode.self, forKey: .envMode) ?? .inherit
        envOverlays = try c.decodeIfPresent([EnvOverlayOp].self, forKey: .envOverlays) ?? []
        themeId = try c.decodeIfPresent(String.self, forKey: .themeId) ?? "default"
        accentColorHex = try c.decodeIfPresent(String.self, forKey: .accentColorHex)
        closePolicy = try c.decodeIfPresent(ClosePolicy.self, forKey: .closePolicy) ?? .confirmIfActive
        isBuiltin = try c.decodeIfPresent(Bool.self, forKey: .isBuiltin) ?? false
        available = try c.decodeIfPresent(Bool.self, forKey: .available) ?? true
        version = try c.decodeIfPresent(String.self, forKey: .version)
        unavailableReason = try c.decodeIfPresent(String.self, forKey: .unavailableReason)
    }

    public var resolvedAccentHex: String {
        accentColorHex ?? shell.defaultAccentHex
    }
}

public struct ProfileOverride: Codable, Equatable, Sendable {
    public var name: String?
    public var args: [String]?
    public var defaultCwd: String?
    public var clearDefaultCwd: Bool?
    public var envMode: EnvironmentBaseMode?
    public var envOverlays: [EnvOverlayOp]?
    public var themeId: String?
    public var accentColorHex: String?
    public var closePolicy: ClosePolicy?

    public init(
        name: String? = nil,
        args: [String]? = nil,
        defaultCwd: String? = nil,
        clearDefaultCwd: Bool? = nil,
        envMode: EnvironmentBaseMode? = nil,
        envOverlays: [EnvOverlayOp]? = nil,
        themeId: String? = nil,
        accentColorHex: String? = nil,
        closePolicy: ClosePolicy? = nil
    ) {
        self.name = name
        self.args = args
        self.defaultCwd = defaultCwd
        self.clearDefaultCwd = clearDefaultCwd
        self.envMode = envMode
        self.envOverlays = envOverlays
        self.themeId = themeId
        self.accentColorHex = accentColorHex
        self.closePolicy = closePolicy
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
    public var textColorHex: String?

    public init(
        paneId: String = UUID().uuidString,
        profileId: String,
        title: String? = nil,
        cwd: String? = nil,
        themeId: String? = nil,
        textColorHex: String? = nil
    ) {
        self.paneId = paneId
        self.profileId = profileId
        self.title = title
        self.cwd = cwd
        self.themeId = themeId
        self.textColorHex = textColorHex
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

    public func updatingAllPanes(_ transform: (inout TerminalPaneConfig) -> Void) -> LayoutNode {
        switch self {
        case .terminal(var config):
            transform(&config)
            return .terminal(config)
        case .split(let splitId, let dir, let ratio, let first, let second):
            return .split(
                splitId: splitId,
                direction: dir,
                ratio: ratio,
                first: first.updatingAllPanes(transform),
                second: second.updatingAllPanes(transform)
            )
        }
    }

    public func cloningWithFreshIds(liveCwds: [String: String]) -> LayoutNode {
        switch self {
        case .terminal(let config):
            let fresh = TerminalPaneConfig(
                paneId: UUID().uuidString,
                profileId: config.profileId,
                title: config.title,
                cwd: liveCwds[config.paneId] ?? config.cwd,
                themeId: config.themeId,
                textColorHex: config.textColorHex
            )
            return .terminal(fresh)
        case .split(_, let dir, let ratio, let first, let second):
            return .split(
                splitId: UUID().uuidString,
                direction: dir,
                ratio: ratio,
                first: first.cloningWithFreshIds(liveCwds: liveCwds),
                second: second.cloningWithFreshIds(liveCwds: liveCwds)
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
    public var colorHex: String?
    public var defaultCwd: String?
    public var defaultProfileId: String?
    public var tabs: [WorkspaceTab]
    public var activeTabId: String?
    public var updatedAt: Date

    public static let folderColorPalette: [(name: String, hex: String)] = [
        ("Sky", "#38BDF8"),
        ("Blue", "#3B82F6"),
        ("Emerald", "#4ADE80"),
        ("Teal", "#2DD4BF"),
        ("Amber", "#FBBF24"),
        ("Orange", "#FB923C"),
        ("Coral", "#F87171"),
        ("Violet", "#A78BFA"),
        ("Pink", "#F472B6"),
        ("Slate", "#94A3B8"),
    ]

    public var resolvedColorHex: String {
        colorHex ?? "#38BDF8"
    }

    public init(
        id: String = UUID().uuidString,
        name: String,
        colorHex: String? = nil,
        defaultCwd: String? = nil,
        defaultProfileId: String? = nil,
        tabs: [WorkspaceTab] = [],
        activeTabId: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.defaultCwd = defaultCwd
        self.defaultProfileId = defaultProfileId
        self.tabs = tabs
        self.activeTabId = activeTabId
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, colorHex, defaultCwd, defaultProfileId, tabs, activeTabId, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex)
        defaultCwd = try c.decodeIfPresent(String.self, forKey: .defaultCwd)
        defaultProfileId = try c.decodeIfPresent(String.self, forKey: .defaultProfileId)
        tabs = try c.decodeIfPresent([WorkspaceTab].self, forKey: .tabs) ?? []
        activeTabId = try c.decodeIfPresent(String.self, forKey: .activeTabId)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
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
    public var overrides: [String: ProfileOverride]
    public var hiddenBuiltinIds: [String]
    public var defaultProfileId: String?

    public init(
        schemaVersion: Int = 1,
        customProfiles: [ShellProfile] = [],
        overrides: [String: ProfileOverride] = [:],
        hiddenBuiltinIds: [String] = [],
        defaultProfileId: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.customProfiles = customProfiles
        self.overrides = overrides
        self.hiddenBuiltinIds = hiddenBuiltinIds
        self.defaultProfileId = defaultProfileId
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, customProfiles, overrides, hiddenBuiltinIds, defaultProfileId
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        customProfiles = try c.decodeIfPresent([ShellProfile].self, forKey: .customProfiles) ?? []
        overrides = try c.decodeIfPresent([String: ProfileOverride].self, forKey: .overrides) ?? [:]
        hiddenBuiltinIds = try c.decodeIfPresent([String].self, forKey: .hiddenBuiltinIds) ?? []
        defaultProfileId = try c.decodeIfPresent(String.self, forKey: .defaultProfileId)
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var themeId: String
    public var fontFamily: String
    public var fontSize: Double
    public var lineHeight: Double
    public var scrollbackLines: Int
    public var cursorStyle: CursorStyle
    public var cursorBlink: Bool
    public var copyOnSelect: Bool
    public var confirmMultilinePaste: Bool
    public var optionAsMeta: Bool
    public var restoreWorkspaceOnStart: Bool
    public var showSidebar: Bool
    public var showShellSyntaxHints: Bool
    public var shellIntegrationEnabled: Bool
    public var separateTerminalHistory: Bool
    public var showTabActivityIndicators: Bool
    public var showMenuBarItem: Bool
    public var backdropEffect: BackdropEffect
    public var translucentChrome: Bool
    public var terminalOpacity: Double
    public var ambientEffect: AmbientEffect
    public var ambientEffectIntensity: Double
    public var defaultClosePolicy: ClosePolicy
    public var tabSleepTimeoutMinutes: Int

    public var isTerminalTranslucent: Bool {
        backdropEffect != .none || terminalOpacity < 0.99 || translucentChrome
    }

    public init(
        schemaVersion: Int = 1,
        themeId: String = "cosmos-dark",
        fontFamily: String = "SF Mono",
        fontSize: Double = 11,
        lineHeight: Double = 1.25,
        scrollbackLines: Int = 10000,
        cursorStyle: CursorStyle = .block,
        cursorBlink: Bool = true,
        copyOnSelect: Bool = false,
        confirmMultilinePaste: Bool = true,
        optionAsMeta: Bool = true,
        restoreWorkspaceOnStart: Bool = true,
        showSidebar: Bool = true,
        showShellSyntaxHints: Bool = false,
        shellIntegrationEnabled: Bool = true,
        separateTerminalHistory: Bool = true,
        showTabActivityIndicators: Bool = true,
        showMenuBarItem: Bool = true,
        backdropEffect: BackdropEffect = .underWindow,
        translucentChrome: Bool = true,
        terminalOpacity: Double = 0.88,
        ambientEffect: AmbientEffect = .none,
        ambientEffectIntensity: Double = 0.55,
        defaultClosePolicy: ClosePolicy = .confirmIfActive,
        tabSleepTimeoutMinutes: Int = 15
    ) {
        self.schemaVersion = schemaVersion
        self.themeId = themeId
        self.fontFamily = fontFamily
        self.fontSize = fontSize
        self.lineHeight = lineHeight
        self.scrollbackLines = scrollbackLines
        self.cursorStyle = cursorStyle
        self.cursorBlink = cursorBlink
        self.copyOnSelect = copyOnSelect
        self.confirmMultilinePaste = confirmMultilinePaste
        self.optionAsMeta = optionAsMeta
        self.restoreWorkspaceOnStart = restoreWorkspaceOnStart
        self.showSidebar = showSidebar
        self.showShellSyntaxHints = showShellSyntaxHints
        self.shellIntegrationEnabled = shellIntegrationEnabled
        self.separateTerminalHistory = separateTerminalHistory
        self.showTabActivityIndicators = showTabActivityIndicators
        self.showMenuBarItem = showMenuBarItem
        self.backdropEffect = backdropEffect
        self.translucentChrome = translucentChrome
        self.terminalOpacity = terminalOpacity
        self.ambientEffect = ambientEffect
        self.ambientEffectIntensity = ambientEffectIntensity
        self.defaultClosePolicy = defaultClosePolicy
        self.tabSleepTimeoutMinutes = tabSleepTimeoutMinutes
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, themeId, fontFamily, fontSize, lineHeight, scrollbackLines
        case cursorStyle, cursorBlink, copyOnSelect, confirmMultilinePaste, optionAsMeta
        case restoreWorkspaceOnStart, showSidebar, showShellSyntaxHints, shellIntegrationEnabled, separateTerminalHistory
        case showTabActivityIndicators, showMenuBarItem, backdropEffect, translucentWindow, translucentChrome
        case terminalOpacity, ambientEffect, ambientEffectIntensity, defaultClosePolicy, tabSleepTimeoutMinutes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        themeId = try c.decodeIfPresent(String.self, forKey: .themeId) ?? "cosmos-dark"
        fontFamily = try c.decodeIfPresent(String.self, forKey: .fontFamily) ?? "SF Mono"
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? 11
        lineHeight = try c.decodeIfPresent(Double.self, forKey: .lineHeight) ?? 1.25
        scrollbackLines = try c.decodeIfPresent(Int.self, forKey: .scrollbackLines) ?? 10000
        cursorStyle = try c.decodeIfPresent(CursorStyle.self, forKey: .cursorStyle) ?? .block
        cursorBlink = try c.decodeIfPresent(Bool.self, forKey: .cursorBlink) ?? true
        copyOnSelect = try c.decodeIfPresent(Bool.self, forKey: .copyOnSelect) ?? false
        confirmMultilinePaste = try c.decodeIfPresent(Bool.self, forKey: .confirmMultilinePaste) ?? true
        optionAsMeta = try c.decodeIfPresent(Bool.self, forKey: .optionAsMeta) ?? true
        restoreWorkspaceOnStart = try c.decodeIfPresent(Bool.self, forKey: .restoreWorkspaceOnStart) ?? true
        showSidebar = try c.decodeIfPresent(Bool.self, forKey: .showSidebar) ?? true
        showShellSyntaxHints = try c.decodeIfPresent(Bool.self, forKey: .showShellSyntaxHints) ?? false
        shellIntegrationEnabled = try c.decodeIfPresent(Bool.self, forKey: .shellIntegrationEnabled) ?? true
        separateTerminalHistory = try c.decodeIfPresent(Bool.self, forKey: .separateTerminalHistory) ?? true
        showTabActivityIndicators = try c.decodeIfPresent(Bool.self, forKey: .showTabActivityIndicators) ?? true
        showMenuBarItem = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarItem) ?? true
        if let effect = try c.decodeIfPresent(BackdropEffect.self, forKey: .backdropEffect) {
            backdropEffect = effect
        } else if let legacyTranslucent = try c.decodeIfPresent(Bool.self, forKey: .translucentWindow) {
            backdropEffect = legacyTranslucent ? .underWindow : .none
        } else {
            backdropEffect = .underWindow
        }
        translucentChrome = try c.decodeIfPresent(Bool.self, forKey: .translucentChrome) ?? true
        terminalOpacity = try c.decodeIfPresent(Double.self, forKey: .terminalOpacity) ?? 0.88
        ambientEffect = try c.decodeIfPresent(AmbientEffect.self, forKey: .ambientEffect) ?? .none
        ambientEffectIntensity = try c.decodeIfPresent(Double.self, forKey: .ambientEffectIntensity) ?? 0.55
        defaultClosePolicy = try c.decodeIfPresent(ClosePolicy.self, forKey: .defaultClosePolicy) ?? .confirmIfActive
        tabSleepTimeoutMinutes = max(0, try c.decodeIfPresent(Int.self, forKey: .tabSleepTimeoutMinutes) ?? 15)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(themeId, forKey: .themeId)
        try c.encode(fontFamily, forKey: .fontFamily)
        try c.encode(fontSize, forKey: .fontSize)
        try c.encode(lineHeight, forKey: .lineHeight)
        try c.encode(scrollbackLines, forKey: .scrollbackLines)
        try c.encode(cursorStyle, forKey: .cursorStyle)
        try c.encode(cursorBlink, forKey: .cursorBlink)
        try c.encode(copyOnSelect, forKey: .copyOnSelect)
        try c.encode(confirmMultilinePaste, forKey: .confirmMultilinePaste)
        try c.encode(optionAsMeta, forKey: .optionAsMeta)
        try c.encode(restoreWorkspaceOnStart, forKey: .restoreWorkspaceOnStart)
        try c.encode(showSidebar, forKey: .showSidebar)
        try c.encode(showShellSyntaxHints, forKey: .showShellSyntaxHints)
        try c.encode(shellIntegrationEnabled, forKey: .shellIntegrationEnabled)
        try c.encode(separateTerminalHistory, forKey: .separateTerminalHistory)
        try c.encode(showTabActivityIndicators, forKey: .showTabActivityIndicators)
        try c.encode(showMenuBarItem, forKey: .showMenuBarItem)
        try c.encode(backdropEffect, forKey: .backdropEffect)
        try c.encode(translucentChrome, forKey: .translucentChrome)
        try c.encode(terminalOpacity, forKey: .terminalOpacity)
        try c.encode(ambientEffect, forKey: .ambientEffect)
        try c.encode(ambientEffectIntensity, forKey: .ambientEffectIntensity)
        try c.encode(defaultClosePolicy, forKey: .defaultClosePolicy)
        try c.encode(tabSleepTimeoutMinutes, forKey: .tabSleepTimeoutMinutes)
    }
}

// MARK: - OSC 9;4 Progress State

public enum TerminalProgressKind: String, Equatable, Sendable {
    case hidden
    case normal
    case error
    case indeterminate
    case paused

    var priority: Int {
        switch self {
        case .error: return 4
        case .paused: return 3
        case .normal: return 2
        case .indeterminate: return 1
        case .hidden: return 0
        }
    }
}

public struct TerminalProgressState: Equatable, Sendable {
    public var kind: TerminalProgressKind
    public var percent: Int?

    public init(kind: TerminalProgressKind, percent: Int? = nil) {
        self.kind = kind
        self.percent = percent
    }

    /// Parses an OSC 9;4 payload after the leading `9;` prefix (e.g. `"4;1;65"` or `"4;3"`).
    public static func parseOsc94(_ payloadAfterOsc9: String) -> TerminalProgressState? {
        let parts = payloadAfterOsc9.split(separator: ";", omittingEmptySubsequences: false)
        guard let sub = parts.first, sub == "4" else { return nil }
        guard parts.count >= 2, let stateCode = Int(parts[1].trimmingCharacters(in: .whitespaces)) else {
            return nil
        }

        let rawPercent: Int? = parts.count >= 3
            ? Int(parts[2].trimmingCharacters(in: .whitespaces))
            : nil

        switch stateCode {
        case 0:
            return TerminalProgressState(kind: .hidden, percent: nil)
        case 1:
            return TerminalProgressState(kind: .normal, percent: min(100, max(0, rawPercent ?? 0)))
        case 2:
            return TerminalProgressState(kind: .error, percent: min(100, max(0, rawPercent ?? 100)))
        case 3:
            return TerminalProgressState(kind: .indeterminate, percent: nil)
        case 4:
            return TerminalProgressState(kind: .paused, percent: min(100, max(0, rawPercent ?? 0)))
        default:
            return nil
        }
    }

    public static func mostProminent(in states: [TerminalProgressState]) -> TerminalProgressState? {
        states
            .filter { $0.kind != .hidden }
            .max { lhs, rhs in
                if lhs.kind.priority != rhs.kind.priority {
                    return lhs.kind.priority < rhs.kind.priority
                }
                return (lhs.percent ?? 0) < (rhs.percent ?? 0)
            }
    }
}

// MARK: - Subprocess Inspection

public struct SubprocessInfo: Identifiable, Equatable, Sendable {
    public let pid: pid_t
    public let ppid: pid_t
    public let parentName: String?
    public let depth: Int
    public let name: String
    public let cmdline: String
    public let cwd: String
    public let stdoutPath: String?
    public let stderrPath: String?
    public let stdoutIsPipe: Bool
    public let stderrIsPipe: Bool
    public let listeningPorts: [UInt16]
    public let isForeground: Bool
    public let stateCode: UInt8
    public let startTimeSec: UInt64
    public let residentBytes: UInt64
    public let cpuTimeNs: UInt64

    public var id: pid_t { pid }

    /// Compares all UI-visible fields except live CPU/memory counters, so collapsed
    /// subprocess badges don't trigger SwiftUI invalidations on every poll tick.
    public func matchesStructurally(_ other: SubprocessInfo) -> Bool {
        pid == other.pid
            && ppid == other.ppid
            && parentName == other.parentName
            && depth == other.depth
            && name == other.name
            && cmdline == other.cmdline
            && cwd == other.cwd
            && stdoutPath == other.stdoutPath
            && stderrPath == other.stderrPath
            && stdoutIsPipe == other.stdoutIsPipe
            && stderrIsPipe == other.stderrIsPipe
            && listeningPorts == other.listeningPorts
            && isForeground == other.isForeground
            && stateCode == other.stateCode
            && startTimeSec == other.startTimeSec
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let firstToken = cmdline.split(separator: " ").first.map(String.init) ?? ""
        if !firstToken.isEmpty {
            return URL(fileURLWithPath: firstToken).lastPathComponent
        }
        return "pid \(pid)"
    }

    public var displayCommand: String {
        let trimmed = cmdline.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? displayName : trimmed
    }

    public var redirectedOutputPath: String? {
        stdoutPath ?? stderrPath
    }

    public var isOutputPipedToParent: Bool {
        redirectedOutputPath == nil && (stdoutIsPipe || stderrIsPipe)
    }

    public var parentDisplayLabel: String {
        if let parentName, !parentName.isEmpty {
            return "\(parentName) (\(ppid))"
        }
        return "PID \(ppid)"
    }

    public var stateLabel: String {
        if stateCode == 4 { return "Stopped" }
        return isForeground ? "Foreground" : "Background"
    }

    public var formattedMemory: String {
        guard residentBytes > 0 else { return "—" }
        let mb = Double(residentBytes) / (1024.0 * 1024.0)
        if mb >= 1024.0 {
            return String(format: "%.1f GB", mb / 1024.0)
        }
        if mb >= 10.0 {
            return String(format: "%.0f MB", mb)
        }
        return String(format: "%.1f MB", mb)
    }

    public var formattedCpuTime: String {
        let sec = Double(cpuTimeNs) / 1_000_000_000.0
        if sec < 0.05 { return "0.0s" }
        if sec < 60.0 { return String(format: "%.1fs", sec) }
        let mins = Int(sec) / 60
        let rem = Int(sec) % 60
        return "\(mins)m \(rem)s"
    }

    public func uptimeDescription(at now: Date = Date()) -> String {
        guard startTimeSec > 0 else { return "—" }
        let elapsed = max(0, Int(now.timeIntervalSince1970) - Int(startTimeSec))
        if elapsed < 60 { return "\(elapsed)s" }
        if elapsed < 3600 { return "\(elapsed / 60)m \(elapsed % 60)s" }
        return "\(elapsed / 3600)h \((elapsed % 3600) / 60)m"
    }
}

public struct SubprocessOutputSnapshot: Equatable, Sendable {
    public enum SourceKind: Equatable, Sendable {
        case redirectedFile(path: String)
        case pipedToParent(parentLabel: String)
        case sharedPtyStream
    }

    public let source: SourceKind
    public let text: String
    public let updatedAt: Date

    public init(source: SourceKind, text: String, updatedAt: Date = Date()) {
        self.source = source
        self.text = text
        self.updatedAt = updatedAt
    }

    public var sourceBadge: String {
        switch source {
        case .redirectedFile(let path):
            return "File: \(URL(fileURLWithPath: path).lastPathComponent)"
        case .pipedToParent(let parentLabel):
            return "Piped → \(parentLabel)"
        case .sharedPtyStream:
            return "Shared PTY stream"
        }
    }
}
