---
name: tcosmos-architecture
description: >-
  Explains how the tCosmos dual-platform monorepo is structured (Windows Tauri/Rust/React
  edition and macOS Swift/SwiftUI edition), how PTY sessions, shell integration, and CWD
  persistence work, and how to build and test each platform locally.
---

# tCosmos Architecture & Local Dev Guide

tCosmos is a dual-platform, local-first desktop terminal manager split into two independent native editions at the repo root:

## Repository Layout

```text
tCosmos/
├── windows/                 # Windows edition (Tauri 2 + React 18 + xterm.js + Rust ConPTY)
│   ├── apps/desktop/        # React/Vite frontend + src-tauri/ host
│   ├── crates/              # Modular Rust core:
│   │   ├── terminal-core/   # Shared types, PtyBackend/PtySession traits, AppSettings
│   │   ├── platform-windows/# ConPTY, shell discovery, Win32 env, PEB process_cwd.rs
│   │   ├── shell-adapters/  # OSC 7 / 9;9 / 133 parser + shell integration script generator
│   │   ├── launch-planner/  # Validated LaunchSpec builder + non-intrusive shell hooks
│   │   ├── session-manager/ # PTY I/O workers, backpressure, live CWD snapshots
│   │   ├── persistence/     # Atomic versioned JSON storage (settings/profiles/workspaces)
│   │   ├── environment/     # UTF-16 env inspection & diff
│   │   ├── diagnostics/     # System Doctor & redacted failure reports
│   │   └── terminal-probe/  # CLI diagnostic harness & ConPTY integration tests
│   └── scripts/release.ps1  # Windows release helper
├── macos/                   # macOS edition (Swift 5.9 + SwiftUI + AppKit + CPtyBridge)
│   ├── Sources/CPtyBridge/  # POSIX PTY + libproc live CWD inspection
│   ├── Sources/tCosmos/     # SwiftUI app & native VT100/ANSI renderer
│   ├── Tests/tCosmosTests/  # Swift unit tests
│   └── scripts/             # build_app.sh, install.sh, release.sh
├── .github/workflows/       # Separate build-only release workflows (Windows & macOS)
├── .githooks/               # Local pre-push checks (changelog + typecheck + tests)
├── docs/                    # Architecture plan & ADRs
└── CHANGELOG.md             # Concise changelog used for GitHub Release notes
```

## Key Design Principles

1. **Real Shells, Never Wrappers**: Always launch native shells directly (`pwsh`, `powershell.exe`, `cmd.exe`, Git Bash, WSL on Windows; `zsh`, `bash`, `fish` on macOS). Never substitute one shell for another.
2. **Non-Intrusive Shell Integration**:
   - Windows writes helper scripts into `%APPDATA%\tcosmos\tCosmos\config\shell-integration\` (never touches user profiles like `$PROFILE` or `~/.bashrc`).
   - Emits `OSC 7`, `OSC 9;9`, and `OSC 133;A/B/C/D` for live CWD, exit codes, and command duration.
   - Always bypassed in diagnostic recovery modes (`-NoProfile`, minimal env, etc.).
3. **Zero-Injection CWD Fallback**:
   - Windows reads `RTL_USER_PROCESS_PARAMETERS.CurrentDirectory.DosPath` via `platform-windows/src/process_cwd.rs` (`sessions_snapshot_cwds` IPC, flushed on window close and every 15s).
   - macOS uses `libproc` via `CPtyBridge`.
4. **No Root `target/`**: All Windows build artifacts live in `windows/target/`. Never build from the repo root.

## Local Development & Verification Commands

### Windows (`cd windows`)
- Dev frontend: `npm run dev:desktop`
- Typecheck: `npm run typecheck`
- Frontend tests: `npm run test:desktop`
- Rust tests (including ConPTY integration): `cargo test --workspace`
- Release build: `npm run build:desktop` then `cargo build --release -p tcosmos-desktop`
  - Output binary: `windows/target/release/tcosmos-desktop.exe`

### macOS (`cd macos`)
- Tests: `swift test`
- Debug build + release `.app` bundle (run after every `macos/` fix): `cd macos && swift build && sh ./scripts/build_app.sh`

### Enable Local Git Hooks (once per clone)
```sh
git config core.hooksPath .githooks
```
