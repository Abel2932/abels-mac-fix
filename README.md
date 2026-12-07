# Trackpad Zones

A small background app for MacBooks that adds trackpad and keyboard shortcuts.

**Hold Option and slide one finger on the trackpad:**

| Where | Slide | Changes |
|---|---|---|
| Left edge | up / down | Screen brightness |
| Right edge | up / down | Volume |
| Bottom middle | left / right | Keyboard backlight |

**Option + Right Shift** tiles all open windows so they fit on the screen. Press it again to put them back.
With 3 windows, the one you're using goes full height on the right, and clicking another window swaps it in.

## Install

Works on macOS 13 Ventura or later, on Apple Silicon and Intel Macs.

### Download

1. Download **[TrackpadZones.zip](https://github.com/Abel2932/trackpad-zones/releases/latest/download/TrackpadZones.zip)** and open it to unzip.
2. Drag **Trackpad Zones** into your **Applications** folder, then open it.
3. macOS says it can't verify the app, because it isn't notarized by Apple. Click **Done**, then go to
   **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. You only do this once.

### Or with one Terminal command (no warning)

```sh
curl -fsSL https://raw.githubusercontent.com/abel2932/trackpad-zones/main/install.sh | sh
```

### Then allow it

Open **System Settings → Privacy & Security** and turn on **Trackpad Zones** under:
- **Accessibility**, to change brightness, volume and backlight, and to move windows
- **Input Monitoring**, for the Option + Right Shift shortcut

It starts working as soon as you do. It runs in the background with no window or menu bar icon,
and adds itself to **Login Items** so it starts at every login.

Updating to a new version asks for both permissions again.

## Uninstall

```sh
curl -fsSL https://raw.githubusercontent.com/abel2932/trackpad-zones/main/uninstall.sh | sh
```

Or: turn Trackpad Zones off in **System Settings → General → Login Items**, quit it in
**Activity Monitor**, and drag it from Applications to the Trash.

## Notes

- Reads the trackpad through Apple's private MultitouchSupport framework, so a future macOS update could break it.
- Window tiling only uses the main screen.
- Some apps have a minimum window size and may not shrink to fit exactly.
- Log file: `~/Library/Logs/trackpad-zones.log`
