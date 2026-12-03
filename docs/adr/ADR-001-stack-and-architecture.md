# ADR-001: Desktop Host, Terminal Renderer, and Native Core Stack

- Status: Accepted (initial implementation)
- Date: 2026-11-29

## Decision

1. **Desktop host**: Tauri 2 on Windows using system WebView2, exposing typed IPC commands and ordered output channels (`tauri::ipc::Channel`).
2. **UI**: React + TypeScript + Vite + Zustand for layout/profile/workspace state. Terminal byte streams bypass React state entirely and flow directly into `@xterm/xterm` instances with processed-byte ACK backpressure.
3. **Native core**: Rust workspace (`terminal-core`, `diagnostics`, `environment`, `platform-windows`, `shell-adapters`, `launch-planner`, `session-manager`, `persistence`, `terminal-probe`).
4. **Windows PTY backend**: Direct Win32 ConPTY via the `windows` crate with explicit RAII handle wrappers, `STARTUPINFOEXW` / `PROC_THREAD_ATTRIBUTE_PSEUDOCONSOLE`, `CreateProcessW` with explicit `lpApplicationName` and `CREATE_UNICODE_ENVIRONMENT`, and optional Job Object process-tree tracking.

## Rationale

- Preserves exact control over executable path, command-line quoting, per-child UTF-16 environment blocks, handle inheritance, and shutdown ordering.
- Keeps UI-independent native services reusable across `terminal-probe.exe`, the Tauri desktop host, and future macOS/Linux backends (`platform-unix`).
- Never silently substitutes shells, truncates `PATH`, or mutates host process environment variables.
