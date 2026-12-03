import Foundation

public enum EnvironmentService {
    private static let sensitiveMarkers = [
        "TOKEN", "SECRET", "PASSWORD", "PASSWD", "KEY", "CREDENTIAL",
        "AUTH", "COOKIE", "PRIVATE", "API_KEY", "ACCESS_KEY", "SESSION"
    ]

    public static func isSensitiveName(_ name: String) -> Bool {
        let upper = name.uppercased()
        return sensitiveMarkers.contains { upper.contains($0) }
    }

    public static func captureBaseEnvironment(
        mode: EnvironmentBaseMode,
        userInfo: UserSystemInfo = ShellDiscoveryService.currentUserInfo()
    ) -> [String: String] {
        switch mode {
        case .inherit:
            var env = ProcessInfo.processInfo.environment
            if env["TERM"] == nil {
                env["TERM"] = "xterm-256color"
            }
            if env["COLORTERM"] == nil {
                env["COLORTERM"] = "truecolor"
            }
            env["TERM_PROGRAM"] = "tCosmos"
            return env

        case .fresh:
            let basePath = [
                "/opt/homebrew/bin",
                "/opt/homebrew/sbin",
                "/usr/local/bin",
                "/usr/bin",
                "/bin",
                "/usr/sbin",
                "/sbin",
            ].joined(separator: ":")
            return [
                "HOME": userInfo.homeDirectory,
                "USER": userInfo.username,
                "LOGNAME": userInfo.username,
                "SHELL": userInfo.loginShell,
                "PATH": basePath,
                "TERM": "xterm-256color",
                "COLORTERM": "truecolor",
                "TERM_PROGRAM": "tCosmos",
                "LANG": ProcessInfo.processInfo.environment["LANG"] ?? "en_US.UTF-8",
                "TMPDIR": NSTemporaryDirectory(),
            ]

        case .minimal:
            return [
                "HOME": userInfo.homeDirectory,
                "USER": userInfo.username,
                "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
                "TERM": "xterm-256color",
                "LANG": "en_US.UTF-8",
            ]
        }
    }

    public static func applyOverlays(
        base: [String: String],
        overlays: [EnvOverlayOp]
    ) -> [String: String] {
        var result = base
        for op in overlays {
            switch op {
            case .set(_, let name, let value):
                guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
                result[name] = value

            case .remove(_, let name):
                result.removeValue(forKey: name)

            case .prependPath(_, let name, let entry):
                let trimmed = entry.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                if let existing = result[name], !existing.isEmpty {
                    result[name] = "\(trimmed):\(existing)"
                } else {
                    result[name] = trimmed
                }

            case .appendPath(_, let name, let entry):
                let trimmed = entry.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                if let existing = result[name], !existing.isEmpty {
                    result[name] = "\(existing):\(trimmed)"
                } else {
                    result[name] = trimmed
                }
            }
        }
        return result
    }

    public static func inspect(
        mode: EnvironmentBaseMode,
        overlays: [EnvOverlayOp] = [],
        includeValues: Bool = false
    ) -> EnvironmentDiagnosticReport {
        let env = applyOverlays(base: captureBaseEnvironment(mode: mode), overlays: overlays)
        let sortedKeys = env.keys.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

        var totalBytes = 0
        var summaries: [EnvVariableSummary] = []
        for key in sortedKeys {
            let value = env[key] ?? ""
            let bytes = key.utf8.count + value.utf8.count
            totalBytes += bytes
            let sensitive = isSensitiveName(key)
            let preview: String?
            if !includeValues {
                preview = nil
            } else if sensitive {
                preview = value.isEmpty ? "" : "[REDACTED \(value.count) chars]"
            } else {
                preview = String(value.prefix(240))
            }
            summaries.append(
                EnvVariableSummary(
                    name: key,
                    byteCount: value.utf8.count,
                    isSensitive: sensitive,
                    isEmpty: value.isEmpty,
                    valuePreview: preview
                )
            )
        }

        let pathDiagnostics = analyzePath(env["PATH"])
        var warnings: [String] = []
        if pathDiagnostics.missingCount > 0 {
            warnings.append("PATH contains \(pathDiagnostics.missingCount) missing directory entry(ies).")
        }
        if pathDiagnostics.duplicateCount > 0 {
            warnings.append("PATH contains \(pathDiagnostics.duplicateCount) duplicate entry(ies).")
        }
        if pathDiagnostics.emptyCount > 0 {
            warnings.append("PATH contains \(pathDiagnostics.emptyCount) empty segment(s) (trailing or double ':').")
        }

        let requiredCore = ["HOME", "PATH", "TERM"]
        let missingCore = requiredCore.filter { (env[$0] ?? "").isEmpty }
        if !missingCore.isEmpty {
            warnings.append("Missing core environment variable(s): \(missingCore.joined(separator: ", ")).")
        }

        return EnvironmentDiagnosticReport(
            mode: mode,
            variableCount: env.count,
            totalBytes: totalBytes,
            warnings: warnings,
            missingCoreVariables: missingCore,
            pathDiagnostics: pathDiagnostics,
            variables: summaries
        )
    }

    public static func analyzePath(_ rawPath: String?) -> PathDiagnostics {
        guard let rawPath else {
            return PathDiagnostics(
                present: false,
                totalBytes: 0,
                entryCount: 0,
                emptyCount: 0,
                duplicateCount: 0,
                missingCount: 0,
                entries: []
            )
        }
        let fm = FileManager.default
        let parts = rawPath.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        var seen = Set<String>()
        var emptyCount = 0
        var duplicateCount = 0
        var missingCount = 0
        var entries: [PathEntryDiagnostic] = []

        for (idx, raw) in parts.enumerated() {
            let isEmpty = raw.trimmingCharacters(in: .whitespaces).isEmpty
            if isEmpty { emptyCount += 1 }
            let normalized = (raw as NSString).standardizingPath
            let isDuplicate = !isEmpty && !seen.insert(normalized).inserted
            if isDuplicate { duplicateCount += 1 }

            var isDir: ObjCBool = false
            let exists = !isEmpty && fm.fileExists(atPath: normalized, isDirectory: &isDir) && isDir.boolValue
            if !isEmpty && !exists { missingCount += 1 }

            entries.append(
                PathEntryDiagnostic(
                    index: idx,
                    raw: raw,
                    isEmpty: isEmpty,
                    isDuplicate: isDuplicate,
                    exists: exists
                )
            )
        }

        return PathDiagnostics(
            present: true,
            totalBytes: rawPath.utf8.count,
            entryCount: parts.count,
            emptyCount: emptyCount,
            duplicateCount: duplicateCount,
            missingCount: missingCount,
            entries: entries
        )
    }

    public static func compare(
        baseMode: EnvironmentBaseMode,
        targetMode: EnvironmentBaseMode
    ) -> EnvironmentDiffReport {
        let baseEnv = captureBaseEnvironment(mode: baseMode)
        let targetEnv = captureBaseEnvironment(mode: targetMode)
        let allKeys = Set(baseEnv.keys).union(targetEnv.keys).sorted()

        var added: [EnvDiffItem] = []
        var removed: [EnvDiffItem] = []
        var changed: [EnvDiffItem] = []
        var unchangedCount = 0

        for key in allKeys {
            let b = baseEnv[key]
            let t = targetEnv[key]
            let sensitive = isSensitiveName(key)
            switch (b, t) {
            case (nil, let tv?):
                added.append(EnvDiffItem(name: key, baseBytes: nil, targetBytes: tv.utf8.count, isSensitive: sensitive))
            case (let bv?, nil):
                removed.append(EnvDiffItem(name: key, baseBytes: bv.utf8.count, targetBytes: nil, isSensitive: sensitive))
            case (let bv?, let tv?):
                if bv == tv {
                    unchangedCount += 1
                } else {
                    changed.append(
                        EnvDiffItem(
                            name: key,
                            baseBytes: bv.utf8.count,
                            targetBytes: tv.utf8.count,
                            isSensitive: sensitive
                        )
                    )
                }
            case (nil, nil):
                break
            }
        }

        let baseTotal = baseEnv.reduce(0) { $0 + $1.key.utf8.count + $1.value.utf8.count }
        let targetTotal = targetEnv.reduce(0) { $0 + $1.key.utf8.count + $1.value.utf8.count }

        return EnvironmentDiffReport(
            baseMode: baseMode,
            targetMode: targetMode,
            baseTotalBytes: baseTotal,
            targetTotalBytes: targetTotal,
            added: added,
            removed: removed,
            changed: changed,
            unchangedCount: unchangedCount
        )
    }
}
