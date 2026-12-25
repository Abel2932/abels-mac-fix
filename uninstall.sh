#!/bin/sh
# Removes Abel's Mac Fix (and Trackpad Zones, its earlier name) and stops it from starting at login.
#   curl -fsSL https://raw.githubusercontent.com/Abel2932/abels-mac-fix/main/uninstall.sh | sh
remove() {  # remove <app name> <executable>
    for dir in "$HOME/Applications" /Applications; do
        if [ -d "$dir/$1.app" ]; then
            "$dir/$1.app/Contents/MacOS/$2" --unregister 2>/dev/null || true   # remove it from Login Items
            pkill -f "$dir/$1.app/Contents/MacOS/$2" 2>/dev/null || true
            rm -rf "$dir/$1.app"
        fi
    done
}
remove "Abel's Mac Fix" abels-mac-fix
remove "Trackpad Zones" trackpad-zones
# The older build-from-source version ran as a launch agent.
launchctl bootout "gui/$(id -u)/com.trackpadzones.agent" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/com.trackpadzones.agent.plist"
# Drag to switch apps turns off one Dock setting; put it back if the app changed it.
if [ "$(defaults read com.trackpadzones.agent dockSpringOff 2>/dev/null)" = 1 ]; then
    defaults delete com.apple.dock spring-to-expose 2>/dev/null || true
    killall Dock 2>/dev/null || true
fi
defaults delete com.trackpadzones.agent 2>/dev/null || true   # its saved settings
rm -f "$HOME/Library/Application Support/Abel's Mac Fix/pins.json"   # pinned clipboard texts
rmdir "$HOME/Library/Application Support/Abel's Mac Fix" 2>/dev/null || true
echo "Abel's Mac Fix removed. You can also remove it from Accessibility and Input Monitoring"
echo "in System Settings > Privacy & Security."
