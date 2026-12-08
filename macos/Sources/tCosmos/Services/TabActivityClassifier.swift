import SwiftUI

public enum TabActivityKind: Equatable, Sendable {
    case idle
    case typescriptServer
    case typescript
    case devServer
    case nodejs
    case python
    case rust
    case swift
    case golang
    case docker
    case kubernetes
    case git
    case ssh
    case editor
    case database
    case ai
    case build
    case running

    public var badgeText: String? {
        switch self {
        case .typescriptServer, .typescript: return "TS"
        case .nodejs: return "JS"
        case .python: return "PY"
        case .golang: return "GO"
        default: return nil
        }
    }

    public var sfSymbol: String? {
        switch self {
        case .idle: return nil
        case .typescriptServer, .typescript: return nil // Uses crisp "TS" micro-badge
        case .devServer: return "antenna.radiowaves.left.and.right"
        case .nodejs, .python, .golang: return nil // Uses crisp micro-badge
        case .rust: return "gearshape.2.fill"
        case .swift: return "swift"
        case .docker: return "shippingbox.fill"
        case .kubernetes: return "network"
        case .git: return "arrow.triangle.branch"
        case .ssh: return "lock.shield.fill"
        case .editor: return "doc.text.fill"
        case .database: return "cylinder.split.1x2.fill"
        case .ai: return "sparkles"
        case .build: return "hammer.fill"
        case .running: return "bolt.fill"
        }
    }

    public var hasServerBadgeDot: Bool {
        self == .typescriptServer || self == .devServer
    }

    public var tintColor: Color {
        switch self {
        case .idle: return CosmosUI.accent
        case .typescriptServer, .typescript: return Color(hex: 0x3178C6)
        case .devServer: return Color(hex: 0x4ADE80)
        case .nodejs: return Color(hex: 0x68A063)
        case .python: return Color(hex: 0xFACC15)
        case .rust: return Color(hex: 0xF97316)
        case .swift: return Color(hex: 0xF05138)
        case .golang: return Color(hex: 0x00ADD8)
        case .docker: return Color(hex: 0x2496ED)
        case .kubernetes: return Color(hex: 0x326CE5)
        case .git: return Color(hex: 0xFB923C)
        case .ssh: return Color(hex: 0xA78BFA)
        case .editor: return Color(hex: 0x38BDF8)
        case .database: return Color(hex: 0x2DD4BF)
        case .ai: return Color(hex: 0xC084FC)
        case .build: return Color(hex: 0xFBBF24)
        case .running: return CosmosUI.accent
        }
    }

    public var label: String {
        switch self {
        case .idle: return "Shell Ready"
        case .typescriptServer: return "TypeScript Server"
        case .typescript: return "TypeScript"
        case .devServer: return "Dev Server"
        case .nodejs: return "Node.js / JS"
        case .python: return "Python"
        case .rust: return "Rust / Cargo"
        case .swift: return "Swift"
        case .golang: return "Go"
        case .docker: return "Docker"
        case .kubernetes: return "Kubernetes"
        case .git: return "Git"
        case .ssh: return "SSH Session"
        case .editor: return "Editor"
        case .database: return "Database CLI"
        case .ai: return "AI Assistant"
        case .build: return "Build Tool"
        case .running: return "Running Process"
        }
    }
}

public enum TabActivityClassifier {
    private static let shellNames: Set<String> = [
        "zsh", "-zsh", "bash", "-bash", "fish", "-fish",
        "sh", "-sh", "dash", "csh", "tcsh", "ksh", "pwsh", "login"
    ]

    public static func classify(
        processName: String?,
        cmdline: String?,
        title: String?,
        commandRunning: Bool,
        serverListeningHint: Bool
    ) -> TabActivityKind {
        let rawName = (processName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rawCmd = (cmdline ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let rawTitle = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let isShell = rawName.isEmpty || shellNames.contains(rawName)
        let combined = [rawName, rawCmd, rawTitle].filter { !$0.isEmpty }.joined(separator: " ")

        if isShell && !commandRunning && !serverListeningHint {
            // Even if shell is idle or title wasn't reset, don't show tool icon when back at prompt.
            return .idle
        }

        // AI assistants
        if matchesAny(combined, ["claude", "codex", "gemini", "aider", "ollama", "copilot"]) {
            return .ai
        }

        // TypeScript servers & TypeScript tooling
        let mentionsTs = matchesAny(combined, [
            "tsc", "tsx", "ts-node", "ts-node-dev", "typescript", "typecheck", ".ts", "tsconfig", "nest "
        ])
        let mentionsServer = serverListeningHint || matchesAny(combined, [
            "server", "serve", "vite", "next", "nuxt", "astro", "remix", "webpack",
            "nodemon", "dev", "start", "watch", "uvicorn", "gunicorn", "flask", "django", "rails", "hugo"
        ])

        if mentionsTs && mentionsServer {
            return .typescriptServer
        }
        if mentionsTs {
            return .typescript
        }
        if mentionsServer && matchesAny(combined, ["node", "npm", "pnpm", "yarn", "bun", "deno", "vite", "next", "nuxt", "astro", "remix", "uvicorn", "gunicorn", "flask", "django", "rails", "hugo", "server", "http.server"]) {
            return .devServer
        }
        if serverListeningHint {
            return .devServer
        }

        // Specific languages & tools
        if matchesAny(combined, ["swift", "xcodebuild", "swiftc", "sourcekit"]) {
            return .swift
        }
        if matchesAny(combined, ["cargo", "rustc", "rust-analyzer", "clippy"]) {
            return .rust
        }
        if matchesAny(combined, ["docker", "podman", "docker-compose", "colima"]) {
            return .docker
        }
        if matchesAny(combined, ["kubectl", "helm", "k9s", "minikube", "kind"]) {
            return .kubernetes
        }
        if matchesAny(combined, ["psql", "mysql", "sqlite", "mongosh", "redis-cli", "pgcli"]) {
            return .database
        }
        if matchesAny(combined, ["ssh", "scp", "sftp", "mosh"]) {
            return .ssh
        }
        if matchesAny(combined, ["nvim", "vim", "vi ", "nano", "emacs", "helix", "hx "]) {
            return .editor
        }
        if matchesAny(combined, ["git", "lazygit", "tig", "gh "]) {
            return .git
        }
        if matchesAny(combined, ["python", "pytest", "uvicorn", "pip", "uv ", "poetry"]) {
            return .python
        }
        if rawName == "go" || matchesAny(combined, ["go run", "go test", "go build", "air "]) {
            return .golang
        }
        if matchesAny(combined, ["node", "npm", "pnpm", "yarn", "bun", "deno", "vitest", "jest", "eslint", "prettier"]) {
            return .nodejs
        }
        if matchesAny(combined, ["make", "cmake", "ninja", "gradle", "mvn", "bazel"]) {
            return .build
        }

        return isShell && !commandRunning ? .idle : .running
    }

    public static func detectServerListeningHint(in text: String) -> Bool {
        let lower = text.lowercased()
        let markers = [
            "listening on",
            "server running",
            "server started",
            "started server",
            "ready in ",
            "local:   http",
            "http://localhost:",
            "https://localhost:",
            "http://127.0.0.1:",
            "http://0.0.0.0:",
            "watching for file changes",
            "compiled successfully",
        ]
        return markers.contains { lower.contains($0) }
    }

    private static func matchesAny(_ haystack: String, _ needles: [String]) -> Bool {
        needles.contains { haystack.contains($0) }
    }
}
