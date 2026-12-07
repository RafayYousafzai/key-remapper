#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="${0:A:h}"
ROOT_DIR="${SCRIPT_DIR:h}"
CONFIG="${1:-release}"

cd "$ROOT_DIR"

# 1. Gracefully stop any running KeyRemapperApp FIRST so its CGEventTap Mach port
#    is cleanly invalidated in WindowServer before we touch the .app bundle on disk.
if pgrep -x "KeyRemapperApp" >/dev/null 2>&1; then
    echo "Stopping running KeyRemapperApp safely..."
    killall -TERM KeyRemapperApp 2>/dev/null || true
    for _ in {1..20}; do
        pgrep -x "KeyRemapperApp" >/dev/null 2>&1 || break
        sleep 0.1
    done
fi

echo "Generating AppIcon.icns..."
ICONSET_DIR="$ROOT_DIR/.build/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
swift -module-cache-path /tmp/swift-cache "$ROOT_DIR/scripts/generate-icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$ROOT_DIR/Resources/AppIcon.icns"

echo "Building KeyRemapper ($CONFIG)..."
swift build -c "$CONFIG"

BIN_PATH="$(swift build -c "$CONFIG" --show-bin-path)/KeyRemapperApp"

# Install directly to /Applications/KeyRemapper.app (fallback to ~/Applications if needed)
if [ -w "/Applications" ]; then
    INSTALL_DIR="/Applications"
else
    INSTALL_DIR="$HOME/Applications"
    mkdir -p "$INSTALL_DIR"
fi
APP_DIR="$INSTALL_DIR/KeyRemapper.app"
STAGING_APP="$ROOT_DIR/.build/KeyRemapper.app"

rm -rf "$STAGING_APP" "$ROOT_DIR/dist"
mkdir -p "$STAGING_APP/Contents/MacOS" "$STAGING_APP/Contents/Resources"

cp "$BIN_PATH" "$STAGING_APP/Contents/MacOS/KeyRemapperApp"
chmod +x "$STAGING_APP/Contents/MacOS/KeyRemapperApp"
cp "$ROOT_DIR/Resources/Info.plist" "$STAGING_APP/Contents/Info.plist"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$STAGING_APP/Contents/Resources/AppIcon.icns"

echo "Signing bundle..."
codesign --force --deep --sign - --identifier com.rafaykhan.KeyRemapper "$STAGING_APP"

echo "Installing to $APP_DIR..."
rm -rf "$APP_DIR"
mv "$STAGING_APP" "$APP_DIR"
touch "$APP_DIR"

# Register with macOS LaunchServices so it appears immediately in the Apps drawer & Spotlight
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [ -x "$LSREGISTER" ]; then
    "$LSREGISTER" -f "$APP_DIR" || true
fi

echo "Clearing stale Accessibility entry (ad-hoc rebuild)..."
tccutil reset Accessibility com.rafaykhan.KeyRemapper 2>/dev/null || true

echo "Done! Installed at: $APP_DIR"
