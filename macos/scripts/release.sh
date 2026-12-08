#!/bin/bash
set -euo pipefail

VERSION="${1:-0.2.0}"
TAG="macos-v${VERSION}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
MAC_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
REPO_ROOT="$(cd "$MAC_DIR/.." && pwd)"

cd "$MAC_DIR"
echo "Preparing macOS release: ${TAG}"

echo "[1/4] Running local Swift tests..."
swift test

echo "[2/4] Building tCosmos.app (v${VERSION})..."
./scripts/build_app.sh "$VERSION"

echo "[3/4] Packaging release archive..."
mkdir -p release-artifacts
ZIP_PATH="release-artifacts/tCosmos-${TAG}-arm64.zip"
rm -f "$ZIP_PATH"
ditto -c -k --sequesterRsrc --keepParent tCosmos.app "$ZIP_PATH"

cd "$REPO_ROOT"
echo "[4/4] Tagging and pushing ${TAG}..."
if ! git rev-parse "$TAG" >/dev/null 2>&1; then
    git tag -a "$TAG" -m "tCosmos macOS ${TAG}"
else
    echo "Tag ${TAG} already exists locally; reusing it."
fi

git push origin "$TAG"
echo "Pushed tag ${TAG} — GitHub Actions 'Release macOS' workflow will publish the release."
