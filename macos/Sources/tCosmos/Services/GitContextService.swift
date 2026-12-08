import Foundation

public struct GitRepoStatus: Equatable, Sendable {
    public var branch: String
    public var dirtyCount: Int
    public var ahead: Int
    public var behind: Int
    public var isDetached: Bool

    public init(
        branch: String,
        dirtyCount: Int = 0,
        ahead: Int = 0,
        behind: Int = 0,
        isDetached: Bool = false
    ) {
        self.branch = branch
        self.dirtyCount = dirtyCount
        self.ahead = ahead
        self.behind = behind
        self.isDetached = isDetached
    }

    public var isDirty: Bool { dirtyCount > 0 }

    public var badgeText: String {
        var parts = [branch]
        if dirtyCount > 0 {
            parts.append("• \(dirtyCount)✎")
        }
        if ahead > 0 {
            parts.append("↑\(ahead)")
        }
        if behind > 0 {
            parts.append("↓\(behind)")
        }
        return parts.joined(separator: " ")
    }
}

public enum GitContextService {
    public static func parsePorcelainV2(_ output: String) -> GitRepoStatus? {
        var branchName: String?
        var oidShort: String?
        var isDetached = false
        var ahead = 0
        var behind = 0
        var dirtyCount = 0

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            if line.hasPrefix("# branch.oid ") {
                let oid = String(line.dropFirst("# branch.oid ".count)).trimmingCharacters(in: .whitespaces)
                if oid != "(initial)" && !oid.isEmpty {
                    oidShort = String(oid.prefix(7))
                }
            } else if line.hasPrefix("# branch.head ") {
                let head = String(line.dropFirst("# branch.head ".count)).trimmingCharacters(in: .whitespaces)
                if head == "(detached)" {
                    isDetached = true
                } else if !head.isEmpty {
                    branchName = head
                }
            } else if line.hasPrefix("# branch.ab ") {
                let ab = String(line.dropFirst("# branch.ab ".count))
                for token in ab.split(separator: " ") {
                    if token.hasPrefix("+"), let val = Int(token.dropFirst()) {
                        ahead = val
                    } else if token.hasPrefix("-"), let val = Int(token.dropFirst()) {
                        behind = val
                    }
                }
            } else if line.hasPrefix("1 ") || line.hasPrefix("2 ") || line.hasPrefix("u ") || line.hasPrefix("? ") {
                dirtyCount += 1
            }
        }

        let resolvedBranch: String
        if let branchName, !branchName.isEmpty {
            resolvedBranch = branchName
        } else if isDetached {
            resolvedBranch = oidShort.map { "@\($0)" } ?? "detached"
        } else {
            return nil
        }

        return GitRepoStatus(
            branch: resolvedBranch,
            dirtyCount: dirtyCount,
            ahead: ahead,
            behind: behind,
            isDetached: isDetached
        )
    }

    public static func inspect(directory: String) async -> GitRepoStatus? {
        let trimmed = directory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard hasGitAncestor(at: trimmed) else { return nil }

        return await Task.detached(priority: .utility) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            proc.arguments = ["-C", trimmed, "status", "--porcelain=v2", "--branch", "--untracked-files=normal"]

            let stdout = Pipe()
            let stderr = Pipe()
            proc.standardOutput = stdout
            proc.standardError = stderr

            do {
                try proc.run()
            } catch {
                return nil
            }

            let outData = stdout.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }

            let text = String(decoding: outData, as: UTF8.self)
            return parsePorcelainV2(text)
        }.value
    }

    private static func hasGitAncestor(at path: String) -> Bool {
        var current = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        let fm = FileManager.default
        for _ in 0..<24 {
            let gitEntry = current.appendingPathComponent(".git")
            if fm.fileExists(atPath: gitEntry.path) {
                return true
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break }
            current = parent
        }
        return false
    }
}
