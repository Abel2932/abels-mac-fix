#!/bin/sh
# Installs Trackpad Zones from the latest GitHub release and opens it.
# A curl download isn't marked as "downloaded from the internet", so macOS doesn't show
# the "Apple could not verify" warning that a browser download of the same app gets.
#   curl -fsSL https://raw.githubusercontent.com/Abel2932/abels-mac-fix/main/install.sh | sh
set -e
URL="https://github.com/Abel2932/abels-mac-fix/releases/latest/download/TrackpadZones.zip"
APP="$HOME/Applications/Trackpad Zones.app"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

echo "Downloading Trackpad Zones..."
curl -fsSL "$URL" -o "$WORK/app.zip"

# Replace an earlier copy, including the older build-from-source version that ran as a launch agent.
launchctl bootout "gui/$(id -u)/com.trackpadzones.agent" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/com.trackpadzones.agent.plist"
pkill -f "Trackpad Zones.app/Contents/MacOS/trackpad-zones" 2>/dev/null || true
rm -rf "$APP"
mkdir -p "$HOME/Applications"
ditto -x -k "$WORK/app.zip" "$HOME/Applications"
open "$APP"

echo ""
echo "Trackpad Zones is installed in your Applications folder and starts at every login."
echo "Last step: in System Settings > Privacy & Security, turn on Trackpad Zones under"
echo "Accessibility and Input Monitoring. It starts working as soon as you do."
echo "Its settings are in the menu-bar icon."
