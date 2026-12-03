import Foundation

public struct RecoverySuggestion: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let label: String
    public let description: String
    public let mode: RecoveryMode

    public init(label: String, description: String, mode: RecoveryMode) {
        self.label = label
        self.description = description
        self.mode = mode
    }
}

public struct LaunchFailureReport: Identifiable, Equatable, Sendable {
    public let id: String
    public let sessionId: String
    public let profileId: String
    public let profileName: String
    public let shell: ShellKind
    public let executable: String
    public let arguments: [String]
    public let cwd: String
    public let envMode: EnvironmentBaseMode
    public let stage: LaunchStage
    public let stageSummary: String
    public let exitCode: Int32?
    public let signalNumber: Int32?
    public let startupOutput: String
    public let environmentFindings: [String]
    public let suggestedRecoveries: [RecoverySuggestion]
    public let occurredAt: Date

    public init(
        id: String = UUID().uuidString,
        sessionId: String,
        profileId: String,
        profileName: String,
        shell: ShellKind,
        executable: String,
        arguments: [String],
        cwd: String,
        envMode: EnvironmentBaseMode,
        stage: LaunchStage,
        stageSummary: String,
        exitCode: Int32? = nil,
        signalNumber: Int32? = nil,
        startupOutput: String = "",
        environmentFindings: [String] = [],
        suggestedRecoveries: [RecoverySuggestion] = [],
        occurredAt: Date = Date()
    ) {
        self.id = id
        self.sessionId = sessionId
        self.profileId = profileId
        self.profileName = profileName
        self.shell = shell
        self.executable = executable
        self.arguments = arguments
        self.cwd = cwd
        self.envMode = envMode
        self.stage = stage
        self.stageSummary = stageSummary
        self.exitCode = exitCode
        self.signalNumber = signalNumber
        self.startupOutput = startupOutput
        self.environmentFindings = environmentFindings
        self.suggestedRecoveries = suggestedRecoveries
        self.occurredAt = occurredAt
    }

    public func formattedRedactedReport(homeDirectory: String) -> String {
        let redact: (String) -> String = { text in
            guard !homeDirectory.isEmpty else { return text }
            return text.replacingOccurrences(of: homeDirectory, with: "~")
        }
        var lines: [String] = [
            "tCosmos macOS Launch Failure Report (Redacted)",
            "Occurred: \(ISO8601DateFormatter().string(from: occurredAt))",
            "Profile: \(profileName) (\(shell.rawValue))",
            "Executable: \(redact(executable))",
            "Arguments: \(arguments.joined(separator: " "))",
            "Working Directory: \(redact(cwd))",
            "Environment Mode: \(envMode.rawValue)",
            "Stage: \(stage.rawValue) — \(redact(stageSummary))"
        ]
        if let exitCode {
            lines.append("Exit Code: \(exitCode)")
        }
        if let signalNumber, signalNumber > 0 {
            lines.append("Signal: \(signalNumber)")
        }
        if !environmentFindings.isEmpty {
            lines.append("Environment Findings:")
            for finding in environmentFindings {
                lines.append("  - \(redact(finding))")
            }
        }
        if !startupOutput.isEmpty {
            lines.append("Startup Output (excerpt):")
            lines.append(redact(String(startupOutput.prefix(1024))))
        }
        return lines.joined(separator: "\n")
    }
}

public enum EventLevel: String, Codable, Sendable {
    case info
    case warn
    case error
}

public struct DiagnosticEvent: Identifiable, Codable, Sendable {
    public let id: String
    public let timestamp: Date
    public let category: String
    public let level: EventLevel
    public let sessionId: String?
    public let stage: LaunchStage?
    public let message: String

    public init(
        id: String = UUID().uuidString,
        timestamp: Date = Date(),
        category: String,
        level: EventLevel,
        sessionId: String? = nil,
        stage: LaunchStage? = nil,
        message: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.category = category
        self.level = level
        self.sessionId = sessionId
        self.stage = stage
        self.message = message
    }
}

public struct EnvVariableSummary: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let byteCount: Int
    public let isSensitive: Bool
    public let isEmpty: Bool
    public let valuePreview: String?

    public init(name: String, byteCount: Int, isSensitive: Bool, isEmpty: Bool, valuePreview: String?) {
        self.name = name
        self.byteCount = byteCount
        self.isSensitive = isSensitive
        self.isEmpty = isEmpty
        self.valuePreview = valuePreview
    }
}

public struct PathEntryDiagnostic: Identifiable, Hashable, Sendable {
    public var id: Int { index }
    public let index: Int
    public let raw: String
    public let isEmpty: Bool
    public let isDuplicate: Bool
    public let exists: Bool

    public init(index: Int, raw: String, isEmpty: Bool, isDuplicate: Bool, exists: Bool) {
        self.index = index
        self.raw = raw
        self.isEmpty = isEmpty
        self.isDuplicate = isDuplicate
        self.exists = exists
    }
}

public struct PathDiagnostics: Sendable {
    public let present: Bool
    public let totalBytes: Int
    public let entryCount: Int
    public let emptyCount: Int
    public let duplicateCount: Int
    public let missingCount: Int
    public let entries: [PathEntryDiagnostic]

    public init(
        present: Bool,
        totalBytes: Int,
        entryCount: Int,
        emptyCount: Int,
        duplicateCount: Int,
        missingCount: Int,
        entries: [PathEntryDiagnostic]
    ) {
        self.present = present
        self.totalBytes = totalBytes
        self.entryCount = entryCount
        self.emptyCount = emptyCount
        self.duplicateCount = duplicateCount
        self.missingCount = missingCount
        self.entries = entries
    }
}

public struct EnvironmentDiagnosticReport: Sendable {
    public let mode: EnvironmentBaseMode
    public let variableCount: Int
    public let totalBytes: Int
    public let warnings: [String]
    public let missingCoreVariables: [String]
    public let pathDiagnostics: PathDiagnostics
    public let variables: [EnvVariableSummary]
}

public struct EnvDiffItem: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public let name: String
    public let baseBytes: Int?
    public let targetBytes: Int?
    public let isSensitive: Bool
}

public struct EnvironmentDiffReport: Sendable {
    public let baseMode: EnvironmentBaseMode
    public let targetMode: EnvironmentBaseMode
    public let baseTotalBytes: Int
    public let targetTotalBytes: Int
    public let added: [EnvDiffItem]
    public let removed: [EnvDiffItem]
    public let changed: [EnvDiffItem]
    public let unchangedCount: Int
}

public struct DoctorProfileStatus: Identifiable, Sendable {
    public var id: String
    public let name: String
    public let shell: ShellKind
    public let available: Bool
    public let executable: String?
    public let version: String?
    public let unavailableReason: String?
}

public struct DoctorReport: Sendable {
    public let appName: String
    public let appVersion: String
    public let generatedAt: Date
    public let osVersion: String
    public let architecture: String
    public let ptySupported: Bool
    public let procCwdSupported: Bool
    public let profiles: [DoctorProfileStatus]
    public let recentEvents: [DiagnosticEvent]
    public let notes: [String]
}
