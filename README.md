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

Paste this into Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/abel2932/trackpad-zones/main/install.sh | sh
```

It builds the app on your Mac, so macOS doesn't block it as a download. If Apple's free
Command Line Tools aren't installed, a window opens to install them; run the command again after.

Then open **System Settings → Privacy & Security** and turn on **Trackpad Zones** under:
- **Accessibility**, to change brightness, volume and backlight, and to move windows
- **Input Monitoring**, for the Option + Right Shift shortcut

It starts working as soon as you do, and starts by itself at every login.

Reinstalling or updating builds a new copy, so macOS asks for both permissions again.

## Uninstall

```sh
curl -fsSL https://raw.githubusercontent.com/abel2932/trackpad-zones/main/uninstall.sh | sh
```

## Notes

- Reads the trackpad through Apple's private MultitouchSupport framework, so a future macOS update could break it.
- Window tiling only uses the main screen.
- Some apps have a minimum window size and may not shrink to fit exactly.
- Log file: `~/Library/Logs/trackpad-zones.log`
