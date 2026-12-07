#!/bin/sh
# Removes Trackpad Zones and stops it from starting at login.
#   curl -fsSL https://raw.githubusercontent.com/abel2932/trackpad-zones/main/uninstall.sh | sh
ID="com.trackpadzones.agent"
launchctl bootout "gui/$(id -u)/$ID" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$ID.plist"
rm -rf "$HOME/Applications/Trackpad Zones.app"
echo "Trackpad Zones removed. You can also remove it from Accessibility and Input Monitoring"
echo "in System Settings > Privacy & Security."
