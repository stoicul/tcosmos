# Changelog

Notable user-facing changes to **tCosmos**. Keep entries short, clean, and concise (one line per change).

## [Unreleased]

### Windows
- *(None yet)*

### macOS
- *(None yet)*

## [windows-v0.2.8] - 2027-01-01

### Added
- Added shortcuts for new, close, next, and previous tab, and for terminal font size.
- Added middle-click to close tabs, and a confirmation before closing other tabs.
- Added a "No results" hint to terminal search, and double-click on a split divider to reset it.

### Changed
- New tabs and splits, and terminals behind a closed dialog, now get keyboard focus.
- Split tabs now remember which pane was focused.
- Corrupt settings and workspace files now recover from the previous saved copy.
- Reduced UI stalls and disk writes from background polling and saving.

### Fixed
- Fixed tabs that could not be closed, or restarted and sleeping panes wrongly shown as exited.
- Fixed the multi-line paste confirmation never appearing, and pastes over 256 KB being lost.
- Fixed saved workspaces being overwritten when they could not be loaded.

## [windows-v0.2.7] - 2026-12-25

### Fixed
- Fixed per-terminal command history not being saved or restored across restarts for PowerShell and Git Bash panes.

## [macos-v0.3.4] - 2026-12-24

### Changed
- Reduced macOS energy usage by coalescing PTY output bursts, eliminating idle `git status` and `libproc` polling storms, batching CoreText terminal rendering with dirty-rect cursor blinks, pausing hidden animations/blur, and deduplicating workspace disk writes.

## [macos-v0.3.3] - 2026-12-19

### Added
- Automatic and manual idle tab sleep (`Sleep Tab` / `Wake Terminal`) sparing tabs with running subprocesses or listening ports, with CWD and per-pane command history restoration on wake and a timeout setting in Settings & Command Palette.

### Changed
- Aligned the top-left `tCosmos` logo over the collapsed sidebar rail and updated window and sidebar branding to **Terminal Cosmos**.

## [windows-v0.2.6] - 2026-12-19

### Added
- Automatic and manual idle tab sleep (`Sleep Tab` / `Wake Terminal`) sparing busy/active tabs, with CWD and per-pane command history restoration on wake and a timeout setting in Settings & Command Palette.

### Changed
- Aligned the top-left `tCosmos` logo and updated window and sidebar branding to **Terminal Cosmos**.

## [windows-v0.2.5] - 2026-12-17

### Changed
- Enlarged Windows taskbar icon artwork to full-bleed 99% canvas fill with 9 native DPI ICO sizes.

## [windows-v0.2.4] - 2026-12-10

### Added
- Top-right vertical subprocess bubbles and expandable lens inspector for nested child processes.
- Separate command history per terminal pane (PowerShell & Git Bash) with a toggle in Settings.

### Changed
- Moved command block copy and rerun actions to a right-click context menu with icons so terminal output is never covered.

## [macos-v0.3.2] - 2026-12-10

### Added
- Top-right vertical subprocess bubbles with an expandable lens inspector to view nested subprocess commands, metrics, and live output.
- Separate command history per terminal pane (Zsh, Bash, and Fish) with automatic cleanup on close and a Settings toggle.
- Standard macOS Terminal keyboard shortcuts for word/line navigation, deletion, interrupt (`⌘.`), and scrollback scrolling.

### Changed
- Moved command block Copy Command, Copy Output, and Rerun actions into the right-click context menu with SF Symbol icons.

### Fixed
- Fixed Snowfall ambient effect so bottom snowdrift piles up during inactivity and melts back down when typing or running commands.

## [windows-v0.2.3] - 2026-12-09

### Changed
- Updated the tCosmos app icon and in-app logo to the Observatory orbital `t` mark with a glowing cyan node.
- Added the new Observatory logo to the sidebar header and empty terminal state.

## [macos-v0.3.1] - 2026-12-09

### Changed
- Updated the tCosmos app icon and in-app logo to the Observatory orbital `t` mark with a glowing cyan node.
- Updated the sidebar header and empty terminal state to use the Observatory logo mark.

## [windows-v0.2.2] - 2026-12-09

### Fixed
- Fixed Windows in-app updater failing to replace the executable and relaunch due to `DETACHED_PROCESS` causing the PowerShell update helper to exit early.
- Fixed Snowfall ambient effect so bottom snowdrift piles up during terminal inactivity and melts back down when typing or running commands.

## [windows-v0.2.1] - 2026-12-09

### Fixed
- Enabled `OSC 1337` inline image rendering inside alternate-screen terminal buffers (full-screen TUI apps).
- Removed duplicate workspace pane focus handlers in the desktop store.

## [windows-v0.2.0] - 2026-12-08

### Added
- In-app auto-updater checking `windows-v*` GitHub Releases with a clickable update pill for background download, install, and restart.
- Per-terminal text color picker (presets + custom color) in each pane's color profile menu.
- Tooltips across icon-only buttons and controls.
- Pane Zen Zoom (`Ctrl+Shift+Z` / pane header button) to temporarily expand a split pane to full view.
- `OSC 9;4` native progress bars on pane headers and tab chips with auto-clear on prompt return.
- `OSC 133` command block gutter rails, scrollbar prompt/error minimap ticks, sticky command header, hover copy/rerun actions, and prompt navigation (`Ctrl+Shift+Up/Down`).
- `Ctrl+Click` clickable `OSC 8` hyperlinks, URLs, `localhost:port`, and `file:line:col` paths, plus inline `#hex` / `rgb(...)` color preview swatches.
- Broadcast Input mode (`Ctrl+Shift+B` / pane header sync button) with glowing amber safety rim, plus clickable `:PORT` badges detected from terminal output.
- `OSC 1337` inline image thumbnail rendering and subtle per-profile ambient top-edge glow.
- Live Workspace Exposé (`Ctrl+Shift+O` / tab bar grid button) showing live terminal snippets, status, and jump-to-pane cards across all workspaces.
- Extensible Ambient Terminal Effect setting (`None` / `Snowfall` with activity-driven bottom snowdrift accumulation + intensity slider) in Settings and Command Palette.

### Changed
- Changed default terminal font size to 11.
- Aligned the collapsed sidebar rail header with the tab bar.
- Default tab titles now display the active folder name with the full path in the tab tooltip.

## [macos-v0.3.0] - 2026-12-08

### Added
- Pane Zen Zoom (`Cmd+Shift+Return` / pane header button) to temporarily expand a split pane to full view.
- `OSC 9;4` native progress bars on pane headers and tab chips with auto-clear on prompt return.
- `OSC 133` command block gutter rails, clickable scrollbar prompt/error minimap ticks, sticky command header, hover copy/rerun actions, and prompt navigation (`Cmd+Up/Down`).
- `Cmd+Click` clickable `OSC 8` hyperlinks, URLs, `localhost:port`, and `file:line:col` paths, plus inline `#hex` / `rgb(...)` color preview swatches.
- Broadcast Input mode (`Cmd+Shift+B` / pane header sync button) with glowing amber safety rim, live `libproc` listening `:PORT` pills, and Git branch/dirty status badges in pane headers.
- Pixel-aligned vector rendering for Box Drawing, Block Elements, Powerline, and Braille glyphs, `OSC 1337` inline images, and subtle per-profile ambient top-edge glow.
- Live Workspace Exposé (`Cmd+Shift+O` / tab bar grid button) showing live terminal snippets, status, and jump-to-pane cards across all workspaces.
- Extensible Ambient Terminal Effect setting (`None` / `Snowfall` with activity-driven bottom snowdrift accumulation + intensity slider) in Settings and Command Palette.

## [macos-v0.2.0] - 2026-12-08

### Added
- In-app auto-updater checking `macos-v*` GitHub Releases with a clickable update pill for background download, install, and restart.
- Smart foreground-process tab icons (TypeScript/TS server, Dev Server, Node.js, Python, Rust, Swift, Go, Docker, Kubernetes, Git, SSH, AI, Database, Editor) and proportional output activity glow on tabs.
- Per-terminal text color picker (preset swatches + custom macOS color picker) in each pane's palette popover.
- Responsive anchored hover tooltips across collapsed sidebar rail, tab bar, pane headers, and status bar icons.

### Changed
- Changed default terminal font size to 11.
- Default tab titles now display the active folder name with the full path in the tab tooltip.

### Fixed
- Fixed collapsed sidebar layout so the tab bar clears macOS traffic lights cleanly and the collapsed rail background fills its full width.
- Fixed macOS terminal panes staying at 100×30 on tab switch or initial layout instead of resizing the PTY to the full pane dimensions.
- Fixed UTF-8 decoding in OSC terminal title sequences (fixes mojibake like `â³` in pane titles).

## [macos-v0.1.0] - 2026-12-08

### Added
- Native macOS terminal manager (SwiftUI + AppKit + POSIX `openpty` + `libproc` CWD inspection) with dark-cosmos UI parity to Windows.
- Per-pane headers with live folder leaf badge, OSC 133 command running/exit code/duration indicators, per-pane theme popover, search, split, and restart actions.
- Non-intrusive shell integration for Zsh (`ZDOTDIR`), Bash (`--init-file`), and Fish (`XDG_DATA_DIRS`) without modifying user dotfiles.
- 15 terminal color themes (Developer & macOS Classic), vibrancy/backdrop materials, opacity & translucent chrome controls, and customizable workspace folder colors, renaming, and collapsed sidebar switcher.
- Profile Editor with built-in overrides and env overlays, 3-tab Environment Inspector & Diff, System Doctor, Command Palette, and collapsible sidebar accordions.
- Crisp `>_` macOS menu bar quick-launcher, cursor styles/blink, double/triple-click selection, multiline paste confirmation, and font zoom shortcuts.

### Fixed
- Fixed macOS build under Swift 6.3 by running `AppDelegate` startup inside `MainActor.assumeIsolated`.

## [windows-v0.1.1] - 2026-12-07

### Fixed
- Fixed PowerShell working directory being overwritten back to the startup folder by Win32 PEB fallback on save/exit.
- Synced PowerShell's process directory (`SetCurrentDirectory`) alongside OSC 7 / 9;9 updates.

## [windows-v0.1.0] - 2026-12-07

### Added
- Live working directory persistence across app restarts, pane splits, and restarts (OSC 7 / 9;9 + Win32 PEB fallback).
- Non-intrusive shell integration for PowerShell 5.1, PowerShell 7, CMD, and Git Bash (never modifies user profiles).
- Pane header folder badge, running indicator, last exit code, and command duration (OSC 133), plus a Settings toggle.
- Native Win32 ConPTY terminal core, Windows 11 Acrylic/Mica/Tabbed translucency, per-pane themes, Environment Inspector, System Doctor, and Launch Failure Recovery.
