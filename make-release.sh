#!/bin/sh
# Builds Trackpad Zones.app for Apple Silicon and Intel, zips it, and publishes a GitHub release.
#   ./make-release.sh 1.0.0           build and publish (needs the GitHub CLI, signed in)
#   ./make-release.sh 1.0.0 --local   build only, print the zip's path
set -e
VERSION="${1:?usage: ./make-release.sh <version> [--local]}"
GH="${GH:-gh}"
cd "$(dirname "$0")"
OUT=$(mktemp -d)
APP="$OUT/Trackpad Zones.app"

mkdir -p "$APP/Contents/MacOS"
swiftc -O -target arm64-apple-macos13.0 main.swift -o "$OUT/arm64"
swiftc -O -target x86_64-apple-macos13.0 main.swift -o "$OUT/x86_64"
lipo -create "$OUT/arm64" "$OUT/x86_64" -output "$APP/Contents/MacOS/trackpad-zones"
sed "s/__VERSION__/$VERSION/g" app-Info.plist > "$APP/Contents/Info.plist"
codesign --force --sign - --options runtime "$APP"  # hardened runtime: blocks code injection
ditto -c -k --keepParent "$APP" "$OUT/TrackpadZones.zip"

if [ "$2" = "--local" ]; then echo "$OUT/TrackpadZones.zip"; exit 0; fi

"$GH" release create "v$VERSION" "$OUT/TrackpadZones.zip" --title "Trackpad Zones $VERSION" --notes "Download **TrackpadZones.zip**, unzip it, move **Trackpad Zones** to Applications and open it.

The first time, macOS says it can't verify the app because it isn't notarized by Apple. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. Then turn on Trackpad Zones under **Accessibility** and **Input Monitoring**.

Or install from Terminal, which skips the warning:
\`curl -fsSL https://raw.githubusercontent.com/abel2932/trackpad-zones/main/install.sh | sh\`"
