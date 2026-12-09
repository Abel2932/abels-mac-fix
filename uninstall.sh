#!/bin/sh
# Removes Trackpad Zones and stops it from starting at login.
#   curl -fsSL https://raw.githubusercontent.com/Abel2932/abels-mac-fix/main/uninstall.sh | sh
BIN="Trackpad Zones.app/Contents/MacOS/trackpad-zones"
for dir in "$HOME/Applications" /Applications; do
    if [ -d "$dir/Trackpad Zones.app" ]; then
        "$dir/$BIN" --unregister 2>/dev/null || true   # remove it from Login Items
        pkill -f "$dir/$BIN" 2>/dev/null || true
        rm -rf "$dir/Trackpad Zones.app"
    fi
done
# The older build-from-source version ran as a launch agent.
launchctl bootout "gui/$(id -u)/com.trackpadzones.agent" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/com.trackpadzones.agent.plist"
defaults delete com.trackpadzones.agent 2>/dev/null || true   # its saved settings
echo "Trackpad Zones removed. You can also remove it from Accessibility and Input Monitoring"
echo "in System Settings > Privacy & Security."
