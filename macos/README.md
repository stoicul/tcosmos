# 🪐 tCosmos — Native macOS Terminal Manager

**tCosmos for macOS** is a native Swift & SwiftUI desktop terminal manager with a POSIX `openpty` + `libproc` C bridge (`CPtyBridge`), a CoreGraphics/AppKit VT100/ANSI terminal canvas, split workspaces, transparent environment inspection, and actionable launch failure recovery.

---

## 🌟 Highlights

- **Native Swift + SwiftUI + AppKit**: Built with zero external SPM dependencies (`macOS 13.0+`), transparent `NSVisualEffectView` window vibrancy, and a native macOS menu bar quick-launch item.
- **Direct POSIX PTY Engine (`CPtyBridge`)**: Spawns shells via `openpty`, `setsid`, `TIOCSCTTY`, and `execve` with isolated per-child environments, `TIOCSWINSZ` resize, and `libproc` (`PROC_PIDVNODEPATHINFO`) live CWD fallback.
- **Native ANSI/VT Terminal View**: Supports TrueColor (24-bit RGB), 256-color xterm palettes, alternate screen buffers (`vim`, `less`, `htop`), scrollback, search, copy-on-select, bracketed paste, Option-as-Meta, and macOS Classic (`Pro`, `Homebrew`, `Ocean`, `Silver Aerogel`) + Developer (`Cosmos Dark`, `Dracula`, `Nord`, `Tokyo Night`) themes.
- **macOS Shell Discovery**: Discovers `/bin/zsh`, Homebrew & macOS `bash`, `fish`, `pwsh`, `/bin/sh`, and `/etc/shells` without silent shell substitutions.
- **Diagnostics & Recovery**: Includes System Doctor, Environment Inspector & Diff (`Inherit`, `Fresh`, `Minimal`), and Launch Failure Recovery (`--no-rcs -i`, `--noprofile --norc -i`, fresh/minimal env, redacted diagnostic reports).

---

## 🚀 Build & Install (on macOS)

```bash
cd macos

# Build & run tests
swift test

# Run directly
swift run tCosmos

# Or build .app bundle and install to /Applications/tCosmos.app
chmod +x scripts/build_app.sh scripts/install.sh
./scripts/install.sh
```

### CLI Diagnostic Modes

```bash
swift run tCosmos --doctor
swift run tCosmos --shells
```

---

## 🏗️ Structure

- `Sources/CPtyBridge/` — C POSIX PTY (`openpty`/`fork`/`execve`) & macOS `libproc` CWD helper
- `Sources/tCosmos/App/` — `AppState` & `AppDelegate` (window, native menus, status bar popover)
- `Sources/tCosmos/Models/` — Profiles, workspaces, split layout tree, diagnostics
- `Sources/tCosmos/Services/` — Shell discovery, environment inspection/diff, launch planner, session manager, atomic JSON persistence
- `Sources/tCosmos/Terminal/` — `TerminalBuffer`, `AnsiVtParser`, `NativeTerminalView` (`NSView` + `NSTextInputClient`)
- `Sources/tCosmos/Views/` — `DashboardView`, `SplitTreeView`, `LaunchFailureView`, `DoctorSheetView`, `EnvironmentInspectorSheetView`, `ProfileEditorSheetView`, `SettingsSheetView`, `CommandPaletteSheetView`
- `Tests/tCosmosTests/` — `XCTest` unit tests
