# Changelog

All notable changes to **tCosmos** are documented in this file.

- Add entries under `## [Unreleased]` as you work (enforced by `.githooks/pre-push` before pushing code changes).
- Before cutting a release tag (`windows-vX.Y.Z` or `macos-vX.Y.Z`), move the relevant items into a `## [windows-vX.Y.Z] - YYYY-MM-DD` or `## [macos-vX.Y.Z] - YYYY-MM-DD` section. GitHub Releases automatically use that section as the release notes.

---

## [Unreleased]

### Windows
- *(No unreleased Windows changes yet)*

### macOS
- *(No unreleased macOS changes yet)*

### Shared / CI
- Added root `CHANGELOG.md` with pre-push enforcement and automated GitHub Release notes extraction.

---

## [windows-v0.1.0] - 2026-12-07

### Added
- **Live Working Directory Persistence on Restart**: Terminals now remember and restore their last working directory across app restarts, tab splits, and pane restarts.
- **Non-Intrusive Shell Integration**: Lightweight, opt-in startup hooks for PowerShell 5.1, PowerShell 7, CMD (`PROMPT` OSC 9;9), and Git Bash emitting `OSC 7`, `OSC 9;9`, and `OSC 133` without modifying user profile files.
- **Win32 Process CWD Fallback**: Native PEB process inspection (`NtQueryInformationProcess` + `ReadProcessMemory`) captures live folder changes even when shell integration is disabled or in safe modes.
- **Pane Header Command Cosmetics**: Displays live folder badge, running indicator, last command exit code (`✓` / `exit N`), and command duration (`OSC 133`) plus a Settings toggle for Shell Integration.
- **Windows-First Terminal Core**: Native Win32 ConPTY launcher, Job Object process-tree cleanup, Windows 11 Acrylic/Mica/Tabbed translucency, per-pane color themes, Environment Inspector, System Doctor, and Launch Failure Recovery.
