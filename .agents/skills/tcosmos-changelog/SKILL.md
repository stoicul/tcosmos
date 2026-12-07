---
name: tcosmos-changelog
description: >-
  Rules and conventions for maintaining CHANGELOG.md in tCosmos. Use whenever finishing
  code changes, preparing a commit/push, or drafting release notes for Windows or macOS.
---

# tCosmos Changelog Guidelines

`CHANGELOG.md` at the repository root is both the project's change history and the **direct source of GitHub Release notes**.

## Style Rules (Clean, Short & Concise)

- **One concise bullet per notable user-facing change** (aim for 1 line, ≤ ~120 chars).
- Write for **users**, not commit diffs: describe *what changed and why it matters*, not internal file/variable names.
- Group items cleanly under standard headings when cutting a release: `### Added`, `### Changed`, `### Fixed`, `### Removed`.
- Avoid noise: do not list typo fixes, minor refactors, or intermediate WIP commits.

## Workflow While Developing

1. After finishing any feature or fix in `windows/` or `macos/`, add a short bullet under `## [Unreleased]` in the matching subsection (`### Windows`, `### macOS`, or `### Shared / CI`).
2. Commit `CHANGELOG.md` alongside (or right after) your code changes **before pushing**.

## Before Cutting a Release Tag

1. Move the relevant bullets from `## [Unreleased]` into a new platform-specific heading at the top of the released list:
   - Windows: `## [windows-vX.Y.Z] - YYYY-MM-DD`
   - macOS: `## [macos-vX.Y.Z] - YYYY-MM-DD`
2. Leave the other platform's unreleased items under `## [Unreleased]`.
3. Verify extraction locally:
   ```sh
   sh .githooks/check-changelog.sh --extract windows-vX.Y.Z
   ```

## Automated Enforcement

`.githooks/pre-push` calls `.githooks/check-changelog.sh --check-push` on every `git push`:
- **Branch push** touching `windows/` or `macos/`: fails if `CHANGELOG.md` was not updated in the pushed commits.
- **Release tag push** (`windows-v*` or `macos-v*`): fails if `CHANGELOG.md` lacks a non-empty `## [<tag>]` section with at least one real bullet item.
