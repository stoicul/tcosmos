---
name: tcosmos-release
description: >-
  Step-by-step runbook for building and publishing separate Windows and macOS GitHub
  Releases in tCosmos while minimizing GitHub Actions minutes and enforcing local checks.
---

# tCosmos Release Workflow (Windows & macOS)

Windows and macOS have **separate release lifecycles, tags, and GitHub Releases**.

## Core Policy: Save GitHub Actions Minutes

- **Never run tests or `tsc` in GitHub Actions.** All typechecking, unit tests, and changelog checks run **locally** via `.githooks/pre-push` before every push.
- **Normal pushes to `main` trigger 0 CI workflows.**
- Release workflows only run when a matching platform tag is pushed (or manually dispatched).

## Tag Naming Convention

| Platform | Tag Format | Workflow | GitHub Release Title |
| :--- | :--- | :--- | :--- |
| **Windows** | `windows-vX.Y.Z` | `.github/workflows/release-windows.yml` | `tCosmos Windows (windows-vX.Y.Z)` |
| **macOS** | `macos-vX.Y.Z` | `.github/workflows/release-macos.yml` | `tCosmos macOS (macos-vX.Y.Z)` |

## Step-by-Step: Publishing a Windows Release

1. **Update version** (if bumping) in `windows/apps/desktop/src-tauri/tauri.conf.json` (and `windows/Cargo.toml` if needed).
2. **Finalize `CHANGELOG.md`**: move Windows bullets from `## [Unreleased]` into `## [windows-vX.Y.Z] - YYYY-MM-DD` (concise, user-facing).
3. **Commit** your changes to `main`.
4. **Build & publish** from `windows/`:
   ```powershell
   # Standard (runs local checks, builds, packages zip, tags & pushes to trigger Release Windows):
   .\scripts\release.ps1 -Version 0.1.0

   # If you already built target\release\tcosmos-desktop.exe just now:
   .\scripts\release.ps1 -Version 0.1.0 -SkipBuild

   # Zero GitHub Actions minutes (requires `gh` CLI installed & authenticated):
   .\scripts\release.ps1 -Version 0.1.0 -LocalUpload
   ```
5. GitHub Actions automatically extracts `## [windows-vX.Y.Z]` from `CHANGELOG.md` as the release notes and attaches `tCosmos-windows-vX.Y.Z-x64.zip` + `tcosmos-desktop.exe`.

## Step-by-Step: Publishing a macOS Release

1. **Update version** (if bumping) in `macos/scripts/build_app.sh` (`CFBundleShortVersionString`).
2. **Finalize `CHANGELOG.md`**: move macOS bullets from `## [Unreleased]` into `## [macos-vX.Y.Z] - YYYY-MM-DD`.
3. **Commit** your changes to `main`.
4. **Build & publish** on macOS:
   ```bash
   ./macos/scripts/release.sh 0.1.0
   ```
5. GitHub Actions runs `macos/scripts/build_app.sh` (build-only), extracts `## [macos-vX.Y.Z]` from `CHANGELOG.md`, and publishes `tCosmos-macos-vX.Y.Z-arm64.zip`.
