# 🪐 tCosmos

**tCosmos** is a fast, local-first desktop terminal manager engineered for developers and power users to organize split-pane workspaces, launch native shells reliably, inspect environments transparently, and diagnose startup failures.

## 💻 Platforms

tCosmos is built as two dedicated native platform editions:

- **[macOS](./macos)**: Native macOS terminal manager built with **Swift & SwiftUI** + AppKit + POSIX PTY (`CPtyBridge`).
- **[Windows](./windows)**: Windows desktop application built with **Tauri 2 (WebView2)**, **React 18 + TypeScript + `@xterm/xterm`**, and a **Rust** core powered by Win32 ConPTY.

---

### 🍎 macOS Edition (`macos/`)
- Native Swift 5.9 + SwiftUI + AppKit (`macOS 13+`) with zero external SPM dependencies.
- Direct POSIX pseudoterminal engine (`openpty`, `setsid`, `TIOCSCTTY`, `execve`) and `libproc` live CWD inspection via `CPtyBridge`.
- Native CoreGraphics/AppKit VT100/ANSI terminal canvas (TrueColor, 256-color, alternate screen, scrollback, bracketed paste, Option-as-Meta, macOS Classic & Developer themes).
- Automatic discovery of `/bin/zsh`, Homebrew/system `bash`, `fish`, `pwsh`, `/bin/sh`, and `/etc/shells`.
- Menu bar quick-launcher, translucent `NSVisualEffectView` vibrancy, System Doctor, Environment Inspector & Diff, and Launch Failure Recovery (`--no-rcs -i`, `--noprofile --norc -i`, fresh/minimal env).
- For build and `/Applications/tCosmos.app` install instructions, see [macOS README](./macos/README.md).

### 🪟 Windows Edition (`windows/`)
- Tauri 2 (WebView2) + React 18 + TypeScript + Zustand + `@xterm/xterm` + modular Rust workspace (`crates/`).
- Direct Win32 ConPTY shell launching (`CreateProcessW` + `CREATE_UNICODE_ENVIRONMENT` + `EXTENDED_STARTUPINFO_PRESENT`) with MS CRT-quoted arguments and per-child UTF-16 environment blocks.
- Native shell discovery for PowerShell 7 (`pwsh`), Windows PowerShell 5.1, Command Prompt (`cmd.exe`), Git Bash, and WSL — zero hidden shell substitutions.
- Job Object process-tree cleanup, Windows 11 DWM Acrylic/Mica/Tabbed backdrop effects, and standalone diagnostic CLI (`terminal-probe`).
- For dev setup, test suites, and build instructions, see [Windows README](./windows/README.md).

---

## Architecture Docs

- [Architecture & Product Plan](docs/windows-first-terminal-manager-plan.md)
- [ADR-001: Desktop Host, Terminal Renderer, and Native Core Stack](docs/adr/ADR-001-stack-and-architecture.md)
- [ADR-002: Windows Compatibility and ConPTY](docs/adr/ADR-002-windows-compatibility-and-conpty.md)
