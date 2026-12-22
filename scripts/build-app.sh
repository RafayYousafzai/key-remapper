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

# Universal: the same app runs on Apple silicon and Intel Macs. Building for both needs Xcode;
# with only the Command Line Tools the app is built for this Mac's chip.
ARCHS=(--arch arm64 --arch x86_64)
xcodebuild -version >/dev/null 2>&1 || ARCHS=()

echo "Building KeyRemapper ($CONFIG)..."
swift build -c "$CONFIG" $ARCHS

BIN_PATH="$(swift build -c "$CONFIG" $ARCHS --show-bin-path)/KeyRemapperApp"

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

# App icon: compile the Icon Composer document so macOS draws it in every icon style
# (Default, Dark, Clear, Tinted). Needs Xcode 26+; without it the build uses the flat fallback.
# Both files come from barkit/scripts/generate-icons.swift in the website repo.
if ! xcrun actool "$ROOT_DIR/Resources/AppIcon.icon" --compile "$STAGING_APP/Contents/Resources" \
    --platform macosx --target-device mac --minimum-deployment-target 14.0 \
    --app-icon AppIcon --output-partial-info-plist "$ROOT_DIR/.build/AppIcon-partial.plist" --optimization space >/dev/null 2>&1; then
    echo "    actool unavailable: using the flat icon (install Xcode 26+ for the adaptive one)"
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$STAGING_APP/Contents/Resources/AppIcon.icns"
fi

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
