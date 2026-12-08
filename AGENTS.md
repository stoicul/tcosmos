---
description: Post-fix build and git workflow rules for tCosmos
---

# tCosmos Workspace Rules

## macOS Post-Fix Build
- Whenever you fix a bug or modify code under `macos/`, always trigger a full debug and release `.app` bundle build before finishing:
  ```sh
  cd macos && swift build && sh ./scripts/build_app.sh
  ```
- Note: `.githooks/check-changelog.sh --check-push` reads git pre-push refs from `stdin`; do not invoke it directly without ref input.

## Git & Releases
- **Never** run `git commit`, `git push`, `git tag`, or create/publish a GitHub release unless the user explicitly asks to commit, push, or create a release.
- After finishing code changes without an explicit commit/push/release request, leave changes in the local working tree and report what was modified and verified.
