# tCosmos — Windows-First Terminal Manager

A fast, dependable, local-first desktop terminal manager built for Windows (with cross-platform core boundaries) following the architecture specification in [docs/windows-first-terminal-manager-plan.md](docs/windows-first-terminal-manager-plan.md).

## Core Principles

- **Direct native shell launch via Win32 ConPTY**: launches each shell with its resolved absolute executable path, explicit MS CRT-quoted arguments, and an isolated per-child UTF-16 environment block (`CreateProcessW` + `CREATE_UNICODE_ENVIRONMENT` + `EXTENDED_STARTUPINFO_PRESENT`). Zero hidden CMD, Clink, or shell substitutions.
- **Transparent environment handling**: preserves the user's environment by default; never silently truncates `PATH` or modifies Windows registry/shell profiles. Supports `Inherit`, `Fresh` (`CreateEnvironmentBlock`), and `Minimal` diagnostic modes plus declarative per-session overlays.
- **Actionable startup diagnostics & recovery**: structured Launch Failure & Recovery UI (`-NoProfile`, `/D`, `--noprofile --norc -i`, strip `PSModulePath`, fresh/minimal environment, redacted reports) and read-only System Doctor.
- **Bounded terminal streaming**: `@xterm/xterm` (with Fit, Search, Unicode 11, and WebGL + automatic DOM fallback) driven directly by Tauri 2 channels with 1 MiB / 256 KiB high/low-water processed-byte ACK backpressure.

## Workspace Layout

```text
tCosmos/
  apps/desktop/                 # React + TypeScript + Vite + xterm.js + Tauri 2 desktop host
  crates/
    terminal-core/              # Platform-neutral PTY, profile, workspace, and error contracts
    diagnostics/                # Structured events, redaction, Doctor & failure reports
    environment/                # Case-insensitive Windows env model, overlays, UTF-16 & PATH diagnostics
    platform-windows/           # Win32 RAII, ConPTY backend, CreateEnvironmentBlock, shell discovery
    shell-adapters/             # Profile merging, recovery argument rules, bounded OSC 7/133 parser
    launch-planner/             # Immutable LaunchSpec planning and CWD fallback validation
    session-manager/            # State machine, independent I/O workers, ACK backpressure, window auth
    persistence/                # Versioned atomic JSON storage + corrupt-file recovery
    terminal-probe/             # Standalone native diagnostic CLI + ConPTY integration test suite
  docs/
    windows-first-terminal-manager-plan.md
    adr/
```

## Quick Commands

### Run the Native Diagnostic Probe CLI (`terminal-probe`)

```powershell
cargo run -p terminal-probe -- doctor --redacted
cargo run -p terminal-probe -- shells list
cargo run -p terminal-probe -- env inspect --lengths-only
cargo run -p terminal-probe -- env compare --base inherit --against fresh
cargo run -p terminal-probe -- launch --profile powershell-5.1 --mode no-profile
cargo run -p terminal-probe -- launch --profile cmd --mode minimal
```

### Run All Automated Tests (Rust Unit + Real Windows ConPTY Integration + Frontend)

```powershell
cargo test --workspace
npm run typecheck
npm run test:desktop
```

### Run or Build the Desktop App (Tauri 2)

```powershell
# Development mode (Vite + Tauri desktop window)
npm --workspace @tcosmos/desktop run tauri dev

# Production bundle
npm run build:desktop
cargo build -p tcosmos-desktop --release
```
