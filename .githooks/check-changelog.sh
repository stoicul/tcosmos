#!/usr/bin/env sh
# Changelog validator & release-notes extractor for tCosmos.
# Usage:
#   .githooks/check-changelog.sh --check-push   (reads git pre-push refs from stdin)
#   .githooks/check-changelog.sh --extract <tag>
set -eu

REPO_ROOT="$(git rev-parse --show-toplevel)"
CHANGELOG="$REPO_ROOT/CHANGELOG.md"

extract_section() {
  tag="$1"
  if [ ! -f "$CHANGELOG" ]; then
    return 1
  fi
  awk -v tag="$tag" '
    BEGIN { in_sec = 0 }
    /^## \[/ {
      if (in_sec) { exit }
      if (index($0, "## [" tag "]") == 1) {
        in_sec = 1
        next
      }
    }
    in_sec { print }
  ' "$CHANGELOG"
}

has_release_notes() {
  tag="$1"
  body="$(extract_section "$tag" || true)"
  printf '%s\n' "$body" | grep -Ev '^[[:space:]]*-[[:space:]]+\*\(' | grep -Eq '^[[:space:]]*-[[:space:]]+[^[:space:]]'
}

case "${1:-}" in
  --extract)
    tag="${2:-}"
    if [ -z "$tag" ]; then
      echo "Usage: $0 --extract <tag>" >&2
      exit 1
    fi
    extract_section "$tag"
    ;;

  --check-push)
    if [ ! -f "$CHANGELOG" ]; then
      echo "[pre-push] ERROR: CHANGELOG.md is missing at repository root." >&2
      exit 1
    fi

    zero_sha="0000000000000000000000000000000000000000"
    while read -r local_ref local_sha remote_ref remote_sha; do
      [ -z "${local_ref:-}" ] && continue
      # Deleting a remote ref does not require changelog updates.
      if [ "$local_sha" = "$zero_sha" ]; then
        continue
      fi

      case "$local_ref" in
        refs/tags/windows-v*|refs/tags/macos-v*)
          tag="${local_ref#refs/tags/}"
          if ! has_release_notes "$tag"; then
            echo "[pre-push] ERROR: Release tag '$tag' requires a non-empty '## [$tag]' section with bullet items in CHANGELOG.md." >&2
            exit 1
          fi
          echo "[pre-push] Changelog entry verified for release tag '$tag'."
          ;;
        refs/heads/*)
          if [ "$remote_sha" = "$zero_sha" ]; then
            range="$local_sha"
            changed_files="$(git diff-tree --no-commit-id --name-only -r "$local_sha")"
          else
            range="${remote_sha}..${local_sha}"
            changed_files="$(git diff --name-only "$range")"
          fi

          # Require CHANGELOG.md update whenever windows/ or macos/ code changes are pushed.
          if printf '%s\n' "$changed_files" | grep -Eq '^(windows|macos)/'; then
            if ! printf '%s\n' "$changed_files" | grep -qx 'CHANGELOG.md'; then
              echo "[pre-push] ERROR: You are pushing changes under windows/ or macos/ without updating CHANGELOG.md." >&2
              echo "[pre-push] Please document your changes in CHANGELOG.md (under '## [Unreleased]' or the target release section) and commit before pushing." >&2
              exit 1
            fi
            echo "[pre-push] CHANGELOG.md update verified for pushed commits."
          fi
          ;;
      esac
    done
    ;;

  *)
    echo "Usage: $0 --check-push | --extract <tag>" >&2
    exit 1
    ;;
esac
