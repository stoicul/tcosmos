# 🪐 tCosmos

**tCosmos** is a fast, local-first desktop terminal manager engineered for developers and power users to organize workspaces, launch native shells reliably, inspect environments transparently, and diagnose startup failures across **macOS** and **Windows**.

## 💻 Platforms

tCosmos is built with a shared Tauri 2 + React + TypeScript + `@xterm/xterm` frontend (`apps/desktop/`) and a modular Rust core (`crates/`) with platform-specific PTY, shell discovery, and environment backends:

- **macOS**: Native Apple Silicon & Intel desktop experience built on Tauri 2 (WKWebView) + Rust POSIX PTY / `zsh` & `bash` integration.
- **Windows**: Native Windows 11/10 desktop application built on Tauri 2 (WebView2) + Win32 ConPTY (`platform-windows`) with Acrylic/Mica/Tabbed backdrop support.

---

### 🍎 macOS (`apps/desktop` + Rust Core)
- Tauri 2 desktop host powered by native WKWebView and `@xterm/xterm` (Fit, Search, Unicode 11, WebGL with automatic DOM fallback).
- Native Unix/macOS shell workflows (`zsh`, `bash`, `sh`, PowerShell) with explicit executable resolution and zero hidden substitutions.
- Transparent environment modes (`Inherit`, `Fresh`, `Minimal`) plus per-session declarative overlays and environment diff inspection.
- Split pane workspaces, persistent layouts, command palette, and OSC 7 / 133 working directory & prompt tracking.
- Actionable Launch Failure & Recovery UI (`--noprofile --norc -i`, fresh/minimal environment, redacted diagnostic reports) and read-only System Doctor.

### 🪟 Windows (`apps/desktop` + `crates/platform-windows`)
- Tauri 2 (WebView2) + React 18 + TypeScript + Zustand + Rust native core.
- Direct Win32 ConPTY shell launching (`CreateProcessW` + `CREATE_UNICODE_ENVIRONMENT` + `EXTENDED_STARTUPINFO_PRESENT`) with MS CRT-quoted arguments and per-child UTF-16 environment blocks.
- Native shell discovery for PowerShell 7 (`pwsh`), Windows PowerShell 5.1, Command Prompt (`cmd.exe`), Git Bash, and WSL — never silently substituting shells or truncating `PATH`.
- Job Object process-tree cleanup, Windows 11 DWM Acrylic/Mica/Tabbed backdrop effects, and live process CWD fallback inspection.
- Standalone diagnostic probe CLI (`terminal-probe`) and real ConPTY integration test suite.

---

## Core Principles

- **Direct native shell launch**: Launches each shell with its resolved absolute executable path, explicit arguments, and an isolated per-child environment block — zero hidden wrapper substitutions.
- **Transparent environment handling**: Preserves the user's environment by default; never silently truncates `PATH` or modifies OS registry/shell profiles. Supports `Inherit`, `Fresh`, and `Minimal` diagnostic modes plus declarative per-session overlays.
- **Actionable startup diagnostics & recovery**: Structured Launch Failure & Recovery UI (`-NoProfile`, `/D`, `--noprofile --norc -i`, strip `PSModulePath`, fresh/minimal environment, redacted reports) and read-only System Doctor.
- **Bounded terminal streaming**: `@xterm/xterm` driven directly by Tauri 2 channels with 1 MiB / 256 KiB high/low-water processed-byte ACK backpressure.

## Workspace Layout

```text
tCosmos/
  apps/desktop/                 # React + TypeScript + Vite + xterm.js + Tauri 2 desktop host
  crates/
    terminal-core/              # Platform-neutral PTY, profile, workspace, and error contracts
    diagnostics/                # Structured events, redaction, Doctor & failure reports
    environment/                # Case-insensitive/platform env model, overlays, PATH diagnostics
    platform-windows/           # Win32 RAII, ConPTY backend, CreateEnvironmentBlock, shell discovery
    shell-adapters/             # Profile merging, recovery argument rules, bounded OSC 7/133 parser
    launch-planner/             # Immutable LaunchSpec planning and CWD fallback validation
    session-manager/            # State machine, independent I/O workers, ACK backpressure, window auth
    persistence/                # Versioned atomic JSON storage + corrupt-file recovery
    terminal-probe/             # Standalone native diagnostic CLI + PTY integration test suite
  docs/
    windows-first-terminal-manager-plan.md
    adr/
```

## Quick Commands

### Run the Desktop App (Tauri 2)

```bash
# Development mode (Vite + Tauri desktop window)
npm --workspace @tcosmos/desktop run tauri dev

# Production bundle
npm run build:desktop
cargo build -p tcosmos-desktop --release
```

### Run Automated Tests

```bash
cargo test --workspace
npm run typecheck
npm run test:desktop
```

### Run the Native Diagnostic Probe CLI (`terminal-probe`)

```bash
cargo run -p terminal-probe -- doctor --redacted
cargo run -p terminal-probe -- shells list
cargo run -p terminal-probe -- env inspect --lengths-only
cargo run -p terminal-probe -- env compare --base inherit --against fresh
cargo run -p terminal-probe -- launch --profile powershell-5.1 --mode no-profile
cargo run -p terminal-probe -- launch --profile cmd --mode minimal
```

## Architecture Docs

- [Architecture & Product Plan](docs/windows-first-terminal-manager-plan.md)
- [ADR-001: Desktop Host, Terminal Renderer, and Native Core Stack](docs/adr/ADR-001-stack-and-architecture.md)
- [ADR-002: Windows Compatibility and ConPTY](docs/adr/ADR-002-windows-compatibility-and-conpty.md)
