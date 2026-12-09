#!/bin/sh
# Installs Abel's Mac Fix from the latest GitHub release and opens it.
# A curl download isn't marked as "downloaded from the internet", so macOS doesn't show
# the "Apple could not verify" warning that a browser download of the same app gets.
#   curl -fsSL https://raw.githubusercontent.com/Abel2932/abels-mac-fix/main/install.sh | sh
set -e
URL="https://github.com/Abel2932/abels-mac-fix/releases/latest/download/AbelsMacFix.zip"
APP="$HOME/Applications/Abel's Mac Fix.app"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

echo "Downloading Abel's Mac Fix..."
curl -fsSL "$URL" -o "$WORK/app.zip"

# Replace an earlier copy: this app, or the same app from before it was renamed (Trackpad Zones),
# including the older build-from-source version that ran as a launch agent.
launchctl bootout "gui/$(id -u)/com.trackpadzones.agent" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/com.trackpadzones.agent.plist"
OLD="$HOME/Applications/Trackpad Zones.app"
if [ -d "$OLD" ]; then
    "$OLD/Contents/MacOS/trackpad-zones" --unregister 2>/dev/null || true   # remove it from Login Items
    pkill -f "Trackpad Zones.app/Contents/MacOS/trackpad-zones" 2>/dev/null || true
    rm -rf "$OLD"
fi
pkill -f "Abel's Mac Fix.app/Contents/MacOS/abels-mac-fix" 2>/dev/null || true
rm -rf "$APP"
mkdir -p "$HOME/Applications"
ditto -x -k "$WORK/app.zip" "$HOME/Applications"
open "$APP"

echo ""
echo "Abel's Mac Fix is installed in your Applications folder and starts at every login."
echo "Last step: in System Settings > Privacy & Security, turn on Abel's Mac Fix under"
echo "Accessibility and Input Monitoring. It starts working as soon as you do."
echo "Its settings are in the menu-bar icon."
