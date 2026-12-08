import CPtyBridge
import Foundation

public struct UserSystemInfo: Sendable {
    public let homeDirectory: String
    public let loginShell: String
    public let username: String
}

public enum ShellDiscoveryService {
    public static func currentUserInfo() -> UserSystemInfo {
        var homeBuf = [CChar](repeating: 0, count: 4096)
        var shellBuf = [CChar](repeating: 0, count: 1024)
        var userBuf = [CChar](repeating: 0, count: 256)

        if tcosmos_current_user_info(
            &homeBuf, homeBuf.count,
            &shellBuf, shellBuf.count,
            &userBuf, userBuf.count
        ) == 0 {
            let home = String(cString: homeBuf)
            let shell = String(cString: shellBuf)
            let user = String(cString: userBuf)
            return UserSystemInfo(
                homeDirectory: home.isEmpty ? NSHomeDirectory() : home,
                loginShell: shell.isEmpty ? "/bin/zsh" : shell,
                username: user.isEmpty ? NSUserName() : user
            )
        }
        return UserSystemInfo(
            homeDirectory: NSHomeDirectory(),
            loginShell: ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh",
            username: NSUserName()
        )
    }

    public static func discoverBuiltinProfiles() -> [ShellProfile] {
        let fm = FileManager.default
        var profiles: [ShellProfile] = []
        var seenPaths = Set<String>()

        func addProfile(
            id: String,
            name: String,
            shell: ShellKind,
            candidates: [String],
            args: [String],
            themeId: String = "default",
            accentColorHex: String? = nil
        ) {
            let existing = candidates.first { fm.isExecutableFile(atPath: $0) }
            if let path = existing {
                seenPaths.insert(path)
                let version = queryVersion(executable: path, shell: shell)
                profiles.append(
                    ShellProfile(
                        id: id,
                        name: name,
                        shell: shell,
                        executablePath: path,
                        args: args,
                        defaultCwd: nil,
                        envMode: .inherit,
                        envOverlays: [],
                        themeId: themeId,
                        accentColorHex: accentColorHex ?? shell.defaultAccentHex,
                        closePolicy: .confirmIfActive,
                        isBuiltin: true,
                        available: true,
                        version: version,
                        unavailableReason: nil
                    )
                )
            } else if let primary = candidates.first {
                profiles.append(
                    ShellProfile(
                        id: id,
                        name: name,
                        shell: shell,
                        executablePath: primary,
                        args: args,
                        defaultCwd: nil,
                        envMode: .inherit,
                        envOverlays: [],
                        themeId: themeId,
                        accentColorHex: accentColorHex ?? shell.defaultAccentHex,
                        closePolicy: .confirmIfActive,
                        isBuiltin: true,
                        available: false,
                        version: nil,
                        unavailableReason: "Executable not found at \(primary)"
                    )
                )
            }
        }

        addProfile(
            id: "local.zsh",
            name: "Zsh (macOS Default)",
            shell: .zsh,
            candidates: ["/bin/zsh", "/opt/homebrew/bin/zsh", "/usr/local/bin/zsh"],
            args: ["-l"]
        )

        addProfile(
            id: "local.bash.homebrew",
            name: "Bash (Homebrew)",
            shell: .bash,
            candidates: ["/opt/homebrew/bin/bash", "/usr/local/bin/bash"],
            args: ["-l"]
        )

        addProfile(
            id: "local.bash",
            name: "Bash (macOS /bin/bash)",
            shell: .bash,
            candidates: ["/bin/bash"],
            args: ["-l"]
        )

        addProfile(
            id: "local.fish",
            name: "Fish",
            shell: .fish,
            candidates: ["/opt/homebrew/bin/fish", "/usr/local/bin/fish"],
            args: ["-l"]
        )

        addProfile(
            id: "local.pwsh",
            name: "PowerShell 7 (pwsh)",
            shell: .pwsh,
            candidates: ["/opt/homebrew/bin/pwsh", "/usr/local/bin/pwsh"],
            args: ["-NoLogo"]
        )

        addProfile(
            id: "local.sh",
            name: "POSIX sh",
            shell: .sh,
            candidates: ["/bin/sh"],
            args: ["-i"]
        )

        // Include any additional shells declared in /etc/shells that weren't already matched.
        if let etcShells = try? String(contentsOfFile: "/etc/shells", encoding: .utf8) {
            for rawLine in etcShells.components(separatedBy: .newlines) {
                let path = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !path.isEmpty, !path.hasPrefix("#"), !seenPaths.contains(path) else { continue }
                guard fm.isExecutableFile(atPath: path) else { continue }
                seenPaths.insert(path)
                let exeName = URL(fileURLWithPath: path).lastPathComponent
                let kind = inferShellKind(fromExecutableName: exeName)
                profiles.append(
                    ShellProfile(
                        id: "etc.\(exeName).\(abs(path.hashValue))",
                        name: "\(exeName) (\(path))",
                        shell: kind,
                        executablePath: path,
                        args: kind == .sh ? ["-i"] : ["-l"],
                        isBuiltin: true,
                        available: true,
                        version: queryVersion(executable: path, shell: kind)
                    )
                )
            }
        }

        return profiles
    }

    public static func resolveAllProfiles(doc: ProfilesDocument) -> [ShellProfile] {
        let builtins = discoverBuiltinProfiles()
            .filter { !doc.hiddenBuiltinIds.contains($0.id) }
            .map { profile -> ShellProfile in
                guard let ov = doc.overrides[profile.id] else { return profile }
                var copy = profile
                if let name = ov.name { copy.name = name }
                if let args = ov.args { copy.args = args }
                if ov.clearDefaultCwd == true {
                    copy.defaultCwd = nil
                } else if let cwd = ov.defaultCwd {
                    copy.defaultCwd = cwd
                }
                if let envMode = ov.envMode { copy.envMode = envMode }
                if let envOverlays = ov.envOverlays { copy.envOverlays = envOverlays }
                if let themeId = ov.themeId { copy.themeId = themeId }
                if let accent = ov.accentColorHex { copy.accentColorHex = accent }
                if let closePolicy = ov.closePolicy { copy.closePolicy = closePolicy }
                return copy
            }
        let fm = FileManager.default
        let customs: [ShellProfile] = doc.customProfiles.map { profile in
            var copy = profile
            copy.isBuiltin = false
            let exists = fm.isExecutableFile(atPath: copy.executablePath)
            copy.available = exists
            copy.unavailableReason = exists ? nil : "Executable not found at '\(copy.executablePath)'"
            return copy
        }
        return builtins + customs
    }

    public static func chooseDefaultProfile(
        from profiles: [ShellProfile],
        configuredDefaultId: String?
    ) -> ShellProfile? {
        if let configuredDefaultId,
           let match = profiles.first(where: { $0.id == configuredDefaultId && $0.available }) {
            return match
        }
        let userShell = currentUserInfo().loginShell
        if let loginMatch = profiles.first(where: { $0.executablePath == userShell && $0.available }) {
            return loginMatch
        }
        for preferred in ["local.zsh", "local.bash.homebrew", "local.bash", "local.fish", "local.sh"] {
            if let match = profiles.first(where: { $0.id == preferred && $0.available }) {
                return match
            }
        }
        return profiles.first(where: { $0.available }) ?? profiles.first
    }

    private static func inferShellKind(fromExecutableName name: String) -> ShellKind {
        let lower = name.lowercased()
        if lower.contains("zsh") { return .zsh }
        if lower.contains("bash") { return .bash }
        if lower.contains("fish") { return .fish }
        if lower.contains("pwsh") { return .pwsh }
        if lower == "sh" || lower == "dash" { return .sh }
        return .custom
    }

    private static func queryVersion(executable: String, shell: ShellKind) -> String? {
        guard shell != .sh else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["--version"]
        let outPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = Pipe()
        do {
            try process.run()
            let deadline = Date().addingTimeInterval(0.75)
            while process.isRunning && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.02)
            }
            if process.isRunning {
                process.terminate()
                return nil
            }
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            let firstLine = String(data: data, encoding: .utf8)?
                .components(separatedBy: .newlines)
                .first?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return firstLine?.isEmpty == false ? firstLine : nil
        } catch {
            return nil
        }
    }
}
