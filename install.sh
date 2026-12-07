#!/bin/sh
# Installs Trackpad Zones by building it on this Mac (so macOS doesn't block it as a
# download), puts it in ~/Applications and starts it at every login.
#   curl -fsSL https://raw.githubusercontent.com/abel2932/trackpad-zones/main/install.sh | sh
set -e
REPO="abel2932/trackpad-zones"
ID="com.trackpadzones.agent"
APP="$HOME/Applications/Trackpad Zones.app"
PLIST="$HOME/Library/LaunchAgents/$ID.plist"
LOG="$HOME/Library/Logs/trackpad-zones.log"

if ! xcode-select -p >/dev/null 2>&1; then
    echo "Apple's free Command Line Tools are needed to build Trackpad Zones."
    echo "A window will open to install them. Run this installer again when that finishes."
    xcode-select --install 2>/dev/null || true
    exit 1
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# From a cloned repo use the main.swift next to this script; through curl | sh, download it.
case "$0" in
    *install.sh) cp "$(dirname "$0")/main.swift" "$WORK/main.swift" ;;
    *) curl -fsSL "https://raw.githubusercontent.com/$REPO/main/main.swift" -o "$WORK/main.swift" ;;
esac

echo "Building Trackpad Zones..."
swiftc -O "$WORK/main.swift" -o "$WORK/trackpad-zones"

# Replace any earlier install.
launchctl bootout "gui/$(id -u)/$ID" 2>/dev/null || true
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
cp "$WORK/trackpad-zones" "$APP/Contents/MacOS/trackpad-zones"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>$ID</string>
    <key>CFBundleName</key><string>Trackpad Zones</string>
    <key>CFBundleExecutable</key><string>trackpad-zones</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
EOF
codesign --force --sign - "$APP"

cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$ID</string>
    <key>ProgramArguments</key><array><string>$APP/Contents/MacOS/trackpad-zones</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>StandardOutPath</key><string>$LOG</string>
    <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
EOF
launchctl bootstrap "gui/$(id -u)" "$PLIST"

echo ""
echo "Trackpad Zones is installed and starts at every login."
echo "Last step: in System Settings > Privacy & Security, turn on Trackpad Zones under"
echo "Accessibility and Input Monitoring. It starts working as soon as you do."
