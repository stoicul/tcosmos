#!/bin/bash
set -e

APP_VERSION="${1:-${APP_VERSION:-}}"
if [ -z "$APP_VERSION" ]; then
    TAG_REF="${GITHUB_REF_NAME:-$(git describe --tags --exact-match 2>/dev/null || true)}"
    if [[ "$TAG_REF" =~ ^macos-v([0-9]+\.[0-9]+\.[0-9]+.*)$ ]]; then
        APP_VERSION="${BASH_REMATCH[1]}"
    fi
fi
APP_VERSION="${APP_VERSION:-0.3.1}"

echo "🚀 Building tCosmos v${APP_VERSION} in release mode..."
swift build -c release

APP_NAME="tCosmos"
BUNDLE_DIR="$APP_NAME.app"
CONTENTS_DIR="$BUNDLE_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "📦 Assembling $BUNDLE_DIR..."
rm -rf "$BUNDLE_DIR"
mkdir -p "$MACOS_DIR"
mkdir -p "$RESOURCES_DIR"

# Copy binary
cp ".build/release/$APP_NAME" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

# Generate icon if Assets/AppIcon.icns is missing or out of date
if [ -f "scripts/generate_icon.swift" ] && { [ ! -f "Assets/AppIcon.icns" ] || [ "scripts/generate_icon.swift" -nt "Assets/AppIcon.icns" ]; }; then
    echo "🎨 Generating AppIcon.icns..."
    swift scripts/generate_icon.swift || true
fi

# Copy icons & resources
if [ -f "Assets/AppIcon.icns" ]; then
    cp "Assets/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

cat <<EOF > "$CONTENTS_DIR/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>dev.tcosmos.macos</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$APP_VERSION</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

echo "🔏 Code signing $BUNDLE_DIR..."
codesign --force --deep --sign - "$BUNDLE_DIR"

echo "✨ Build succeeded! $BUNDLE_DIR is ready."
