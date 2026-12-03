#!/bin/bash
set -e

echo "🚀 Building tCosmos..."
./scripts/build_app.sh

echo "📦 Installing tCosmos to /Applications..."
killall tCosmos 2>/dev/null || true
rm -rf /Applications/tCosmos.app
cp -R tCosmos.app /Applications/tCosmos.app
xattr -cr /Applications/tCosmos.app
codesign --force --deep --sign - /Applications/tCosmos.app

echo "✨ tCosmos is now installed in /Applications!"
echo "Launch via Spotlight (Cmd + Space -> tCosmos), Launchpad, or Finder."
open /Applications/tCosmos.app
