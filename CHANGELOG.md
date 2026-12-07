# Changelog

Notable user-facing changes to **tCosmos**. Keep entries short, clean, and concise (one line per change).

## [Unreleased]

### Windows
- *(None yet)*

### macOS
- *(None yet)*

### Shared / CI
- Added workspace agent skills (`.agents/skills/`) and pre-push changelog enforcement.

## [windows-v0.1.0] - 2026-12-07

### Added
- Live working directory persistence across app restarts, pane splits, and restarts (OSC 7 / 9;9 + Win32 PEB fallback).
- Non-intrusive shell integration for PowerShell 5.1, PowerShell 7, CMD, and Git Bash (never modifies user profiles).
- Pane header folder badge, running indicator, last exit code, and command duration (OSC 133), plus a Settings toggle.
- Native Win32 ConPTY terminal core, Windows 11 Acrylic/Mica/Tabbed translucency, per-pane themes, Environment Inspector, System Doctor, and Launch Failure Recovery.
