# tCosmos Visual Terminal Improvements Plan

**Status:** Active Roadmap · December 2026  
**Scope:** Both native editions — **macOS** (`Swift / SwiftUI / AppKit / CoreGraphics`) and **Windows** (`Tauri 2 / React / TypeScript / @xterm/xterm / Rust ConPTY`).

---

## Overview

tCosmos already provides real-shell launching, live CWD persistence, split-pane workspaces, per-pane color themes & text colors, translucent vibrancy/Acrylic/Mica chrome, foreground-process tab badges, and `OSC 133` prompt/exit-code telemetry.

This plan organizes the highest-impact **visual terminal features** into six phases, starting with quick, high-craft visual wins and building toward deeper canvas and workspace capabilities.

---

## Implementation Phases

| Phase | Feature | Primary Visual Value | Platforms | Status |
| --- | --- | --- | --- | --- |
| **1** | **Pane Zen Zoom + `OSC 9;4` Progress Bars** | Instant split-pane focus (`⌘⇧↩` / `Ctrl+Shift+Z`) & native build/download progress bars on pane headers and tabs | macOS & Windows | **Implemented** |
| **2** | **Command Block Gutter Rails & Scrollbar Ticks** | Left-edge status rails per command (`OSC 133`), hover actions (Copy/Rerun/Fold), prompt/error scrollbar minimap ticks, sticky running header | macOS & Windows | **Implemented** |
| **3** | **Clickable Links (`OSC 8` + `file:line`) & Inline Color Swatches** | `⌘/Ctrl+Click` file paths & URLs, plus inline color preview chips next to `#hex` / `rgb(...)` output | macOS & Windows | **Implemented** |
| **4** | **Split-Pane Power Visuals (Broadcast Rim, Port Pills, Git Context)** | Glowing safety border when typing into synced panes, clickable `:PORT` listening badges, lightweight `branch • dirty` header pill | macOS & Windows (Git pill macOS; Windows Git IPC pending Cargo) | **Implemented** |
| **5** | **Canvas & Rendering Upgrades** | Pixel-aligned vector box-drawing/Powerline/Braille glyphs on macOS, `OSC 1337` inline images, per-profile ambient edge glow | macOS & Windows | **Implemented** |
| **6** | **Live Workspace Exposé (`⌘⇧O` / `Ctrl+Shift+O`)** | Bird's-eye grid of all open tabs & split panes with activity badges, CWD, exit status, and live output snippet | macOS & Windows | **Implemented** |

---

## Phase 1 Specification: Pane Zen Zoom + `OSC 9;4` Tab/Pane Progress Bars

### 1A. Pane Zen Zoom

**Problem:** When a tab has 3–4 split panes, inspecting wide compiler output, diffs, or logs forces users to either resize split sashes manually or close neighboring panes.

**Behavior:**
- Each tab tracks an optional `zoomedPaneId: String?` (runtime UI state; never destroys the underlying `LayoutNode` split tree or running PTY sessions).
- Only takes effect when the active tab contains more than 1 pane (`layout.allPaneIds.count > 1`).
- **Toggling Zoom:**
  - **Pane Header Button:** Maximize/restore icon button in every pane header (when `paneCount > 1` or currently zoomed).
  - **Keyboard Shortcut:**
    - macOS: `⌘⇧↩` (Command+Shift+Return) via menu item (`Shell → Toggle Pane Zoom`) and Command Palette.
    - Windows: `Ctrl+Shift+Z` (and Command Palette action).
  - **Auto-Reset Safety:** If the zoomed pane is closed, or the tab layout collapses to a single pane, zoom automatically clears. Switching tabs preserves or restores cleanly without cross-tab ID leaks (stored per-tab in runtime state).
- **Visual Indicators:**
  - When zoomed, `SplitTreeView` renders the zoomed pane's `TerminalPane` at 100% width & height while keeping sibling PTY sessions running in the background.
  - A crisp floating **"Zoomed"** pill appears in the top-right corner of the terminal stage (or highlighted restore button + badge in the pane header) showing the restore shortcut so the user always knows other split panes exist behind it.
  - Tab chip shows a subtle zoom indicator or pane count badge `(3)` so hidden panes remain discoverable.

### 1B. `OSC 9;4` Native Tab & Pane Progress Bars

**Protocol (`OSC 9;4;<state>;<progress>` — ConEmu / Windows Terminal / Ghostty standard):**
- `ESC ] 9 ; 4 ; <state> [; <progress>] BEL` (or `ST` `ESC \`)
- States:
  - `0` — **Hidden / Cleared** (progress complete or dismissed)
  - `1` — **Normal / Determinate** (`progress` clamped `0...100`, default `0`)
  - `2` — **Error** (`progress` clamped `0...100`, defaults to `100` if omitted/0 so error state stays visible)
  - `3` — **Indeterminate** (animated pulse / shimmer when percentage is unknown)
  - `4` — **Paused / Warning** (`progress` clamped `0...100`)
- Note: `OSC 9;9;<path>` continues to be handled exclusively as Windows Terminal CWD reporting and must never collide with `OSC 9;4`.

**Lifecycle & Auto-Cleanup:**
- Whenever a command finishes (`OSC 133;D`), a new prompt starts (`OSC 133;A`), or the session exits/restarts, any lingering active progress state on that pane is cleared automatically (unless explicitly cleared earlier by `OSC 9;4;0`) so bars never get stuck after a Ctrl+C.

**Visual Presentation:**
- **Pane Header Bottom Edge:** A crisp 2px full-width progress track pinned to the bottom edge of the pane header:
  - Normal: accent cyan/theme accent fill (`width = percent%`).
  - Error: danger red fill (`#F87171`).
  - Paused: warning amber fill (`#FBBF24`).
  - Indeterminate: smooth animated shimmer sweep.
  - Optional compact percentage pill (`64%`) in the pane header when determinate/paused.
- **Tab Chip Bottom Edge:** Aggregates progress across all panes in that tab (prioritizing `error` > `paused` > `normal` > `indeterminate`), rendering a sleek 2px progress bar along the bottom edge of the tab chip so users monitor background builds even while working in another tab.

---

## Phase 2 Notes: Command Block Gutter Rails & Scrollbar Minimap

- Extend `TerminalBuffer` (macOS) and xterm.js `IDecoration` / `registerMarker` (Windows) using existing `OSC 133;A/B/C/D` events to record command row spans `{ promptRow, commandStartRow, outputStartRow, endRow, exitCode, durationMs }`.
- Draw 2px left-gutter status rails per block, hover toolbar (`Copy Command`, `Copy Output`, `Fold`), and scrollbar tick marks for quick `⌘↑` / `⌘↓` navigation.

## Phase 3 Notes: Clickable Links & Inline Color Swatches

- Add `OSC 8` hyperlink attribute storage to `TerminalCell` / parser (macOS) and xterm link provider (Windows).
- Add regex-based file path (`path/to/file.ext:line[:col]`) + URL + `localhost:port` hover detection with `⌘/Ctrl+Click` dispatch.
- Render tiny inline color chips next to hex/RGB literals in terminal output.

## Phase 4 Notes: Broadcast Input Rim, Port Pills & Git Context

- Multi-pane input broadcast toggle per tab with an unmistakable glowing amber/purple border around synced panes.
- Non-blocking background inspection of listening TCP sockets (`libproc` / `GetExtendedTcpTable`) for clickable `:PORT` badges in pane headers.
- Debounced lightweight `git status --porcelain=v2 --branch` (or `.git/HEAD` fast read) per unique active CWD.

## Phase 5 Notes: Canvas & Rendering Upgrades

- Custom vector rendering in `NativeTerminalView.swift` for Unicode Box Drawing (`U+2500..U+257F`), Block Elements (`U+2580..U+259F`), Powerline (`U+E0B0..U+E0D4`), and Braille Patterns (`U+2800..U+28FF`).
- `OSC 1337` / Kitty Graphics image placement buffer.

## Phase 6 Notes: Live Workspace Exposé

- Keyboard-triggered (`⌘⇧O` / `Ctrl+Shift+O`) modal grid showing live miniature cards for all open tabs and panes across workspaces.
