# 🪟 tCosmos — Windows Edition

Native Windows terminal manager built with **Tauri 2 (WebView2)**, **React 18 + TypeScript + `@xterm/xterm`**, and a modular **Rust** workspace (`crates/`) powered by direct **Win32 ConPTY** (`platform-windows`).

## Quick Commands

```powershell
# Run automated Rust + ConPTY integration tests
cargo test --workspace

# Typecheck & run frontend tests
npm run typecheck
npm run test:desktop

# Run the desktop app in development mode
npm --workspace @tcosmos/desktop run tauri dev

# Build release bundle
npm run build:desktop
cargo build -p tcosmos-desktop --release

# Run the standalone diagnostic probe CLI
cargo run -p terminal-probe -- doctor --redacted
cargo run -p terminal-probe -- shells list
cargo run -p terminal-probe -- env inspect --lengths-only
```

For the full engineering specification and ADRs, see [../docs/windows-first-terminal-manager-plan.md](../docs/windows-first-terminal-manager-plan.md).
