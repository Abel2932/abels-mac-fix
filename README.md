# Abel's Mac Fix

A small menu-bar app for MacBooks that adds the things macOS is missing: trackpad sliders, window tiling,
a volume slider for every app, clipboard history, a stay-awake switch and a Shift-scroll fix for games.

## What it does

**Trackpad sliders**: hold **Option** and slide one finger on the trackpad.

| Where | Slide | Changes |
|---|---|---|
| Left edge | up / down | Screen brightness |
| Right edge | up / down | Volume |
| Bottom middle | left / right | Keyboard backlight |
| Top middle | left / right | Skip back / forward 5 seconds in the video or song that's playing |

**Window tiling**: **Option + Right Shift** fits all open windows on the screen. Press it again to put them
back. With 3 windows, the one you're using goes full height on the right, and clicking another window swaps it in.

**Volume per app**: every app that's playing sound gets its own volume slider and its own output, so music can
go to your headphones while a call stays on the speakers. Every output you use follows the Mac's volume, so the
volume keys still control everything. When only one app is playing, its slider is the Mac's volume slider.
Needs macOS 14.2 or later.

**Clipboard history**: your last 25 copied texts. Press **Option + Command + C** to open the window, click an
entry to copy it again. It's kept in memory only (never saved to disk), it skips passwords that password
managers mark as secret, and **Clear** empties it.

**Game Shift-scroll fix**: macOS turns Shift + mouse wheel into a sideways scroll, so in games where Shift is
sneak or sprint (like Minecraft) the hotbar scrolls the wrong way while you hold it. While a game is in front,
the wheel keeps scrolling up and down. Other apps and the trackpad aren't affected.

**Stay awake**: keeps the Mac awake for 30 minutes, 1, 2 or 3 hours, even with the lid closed, so long
downloads, builds or other jobs keep running. It asks for your password the first time, and turns itself off
when the time is up, below 20% battery, or when the app quits. Don't put the Mac in a bag while it's on.

Everything can be turned on or off, and the trackpad zones resized, from the **menu-bar icon**.

## Install

Works on macOS 13 Ventura or later, on Apple Silicon and Intel Macs.

### Download

1. Download **[AbelsMacFix.zip](https://github.com/Abel2932/abels-mac-fix/releases/latest/download/AbelsMacFix.zip)** and open it to unzip.
2. Drag **Abel's Mac Fix** into your **Applications** folder, then open it.
3. macOS says it can't verify the app, because it isn't notarized by Apple. Click **Done**, then go to
   **System Settings → Privacy & Security**, scroll down and click **Open Anyway**. You only do this once.

### Or with one Terminal command (no warning)

```sh
curl -fsSL https://raw.githubusercontent.com/Abel2932/abels-mac-fix/main/install.sh | sh
```

### Then allow it

Open **System Settings → Privacy & Security** and turn on **Abel's Mac Fix** under:
- **Accessibility**, to change brightness, volume and backlight, move windows and fix Shift-scrolling in games
- **Input Monitoring**, for the Option + Right Shift shortcut
- **System Audio Recording** (macOS asks the first time you change an app's volume), so it can turn that
  app's sound up or down. Nothing is recorded or saved.

It adds itself to **Login Items** so it starts at every login.

Updating to a new version asks for the permissions again.

## Uninstall

```sh
curl -fsSL https://raw.githubusercontent.com/Abel2932/abels-mac-fix/main/uninstall.sh | sh
```

Or: choose **Quit Abel's Mac Fix** from the menu-bar icon, turn it off in
**System Settings → General → Login Items**, and drag it from Applications to the Trash.

## Notes

- Reads the trackpad through Apple's private MultitouchSupport framework, and skips in videos and music through the
  private MediaRemote framework, so a future macOS update could break them.
- Window tiling only uses the main screen. Some apps have a minimum window size and may not shrink to fit exactly.
- An app whose volume you've changed plays through Abel's Mac Fix. If Abel's Mac Fix quits, its sound goes back
  to normal straight away.
- Log file: `~/Library/Logs/abels-mac-fix.log`

## License

Free to use, share and change, as long as you keep the credit to Abel2932, say what you changed, and share it
under the same terms. **Selling it, or anything made with its code, is not allowed.** See [LICENSE](LICENSE).
