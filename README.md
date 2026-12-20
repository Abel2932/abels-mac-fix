# Abel's Mac Fix

A small, free menu-bar app for MacBooks that adds the things macOS is missing: trackpad sliders, window tiling,
Finder cut and paste, a volume slider for every app, clipboard history, mouse fixes and a stay-awake switch.

Everything is turned on or off from the **menu-bar icon**; the rest is under **Settings…** (Command + ,).
Light on your Mac: about **12 MB** of memory and close to **0% CPU** while idle.

## What it does

### Trackpad sliders *(on)*

Hold **Option** and slide one finger along an edge of the trackpad. The middle of the trackpad works as normal.

| Edge | Slide | Changes |
|---|---|---|
| Left | up / down | Screen brightness |
| Right | up / down | Volume |
| Bottom middle | left / right | Keyboard backlight |
| Top middle | left / right | Skip 5 seconds back / forward in what's playing |

**Size** and **Speed** in the menu make the strips wider or narrower and the steps longer or shorter.

### Windows *(on)*

| Shortcut | Does |
|---|---|
| **Option + Right Shift** | Fit every window on the screen; press again to put them all back |
| **Control + Option + ← / →** | Left / right half |
| **Control + Option + Return** | Fill the screen (without full screen) |
| **Control + Option + Command + ← / →** | Move the window to the other screen |

- **Fit every window** lays the windows out in a grid. With three, the one you click gets the big right half; turn
  that off with **With 3 windows, the one you click gets the big spot** in Settings → Windows.
- **One-handed tiling** *(off, Settings → Windows)*: **Right Option + ← / →** halves, **↑** fill (again to undo),
  **↓** swap the two halves. While it's on, Right Option + arrow no longer jumps word by word; left Option still does.

### More switches

| Feature | How | Default |
|---|---|---|
| **Volume per app** | A slider and an output for every app playing sound, e.g. music in headphones, a call on the speakers (macOS 14.2+) | On |
| **Volume per output** | Remembers your volume for speakers and each pair of headphones | On |
| **Clipboard history** | **Option + Command + C** shows your last 25 copies; click one to copy it again. Kept in memory only, passwords skipped | On |
| **Finder cut and paste** | **Command + X**, then **Command + V** moves files. **Option + Command + P** copies a file's path | On |
| **Mic mute** | **Right Option + M** mutes every microphone for every app (Right Option + M then no longer types µ) | Off |
| **Drag to switch apps** | While dragging a file, rest it on a window or Dock icon and that app comes to the front. The Dock restarts once when you switch it | Off |
| **Mouse** | Smooth scrolling, back / forward on the side buttons, reverse only the mouse wheel, Shift + scroll fix for games | Side buttons and game fix on |
| **Dock** | Click the active app's Dock icon to hide it; instant Dock popup | Off |
| **Hold ⌘Q to quit** | A quick Command + Q does nothing; hold it for half a second to quit | Off |
| **Bluetooth off with the lid closed** | So a closed Mac can't take your headphones from your phone | Off |

### Stay awake

- **Stay Awake** in the menu keeps the Mac awake, lid closed included, until you turn it off or for 15 min to 3 h.
  It asks for your password once per start, stops at 20% battery, and shouldn't be used in a bag.
- **Until a task is done** *(Settings → Stay Awake)*: pick apps like Terminal, or connect Claude Code, Codex or
  Gemini CLI. The Mac stays awake while they work, then keeps awake, sleeps, or sleeps right away, as you choose.
- **Screen glow** *(off)*: the screen edges glow red when Claude Code needs you and yellow when an agent finishes.

## Install

Works on macOS 13 Ventura or later, Apple Silicon and Intel.

1. Download **[AbelsMacFix.zip](https://github.com/Abel2932/abels-mac-fix/releases/latest/download/AbelsMacFix.zip)**,
   unzip it and drag **Abel's Mac Fix** into **Applications**.
2. Open it. macOS says it can't verify the app, because it isn't notarized by Apple: click **Done**, then
   **System Settings → Privacy & Security → Open Anyway**. Only the first time.

Or install with one Terminal command, which skips that warning:

```sh
curl -fsSL https://raw.githubusercontent.com/Abel2932/abels-mac-fix/main/install.sh | sh
```

**Virus check:** version 1.6.0 was scanned on VirusTotal and [none of the 64 engines flagged it](https://www.virustotal.com/gui/file/e5ab420cbedd1ba4556e6ec768fd4016f41e445c5e4dee03487d279258ccdef9).

![VirusTotal: 0 of 64 security vendors flagged Abel's Mac Fix 1.6.0](images/virustotal-1.6.0.png)

### Permissions

Turn on **Abel's Mac Fix** in **System Settings → Privacy & Security** under:
- **Accessibility**: the sliders, moving windows and the mouse fixes. Shortcuts only watch their own keys, never
  what you type.
- **Input Monitoring**: the Option + Right Shift shortcut.
- **System Audio Recording** (asked the first time you change an app's volume): to turn that app up or down.
  Nothing is recorded.
- **Bluetooth** (only for the lid-closed switch): to turn Bluetooth off and on.

It starts at every login. After an update, macOS asks for Accessibility and Input Monitoring again.

## Uninstall

```sh
curl -fsSL https://raw.githubusercontent.com/Abel2932/abels-mac-fix/main/uninstall.sh | sh
```

Or quit it from the menu-bar icon, remove it from **System Settings → General → Login Items**, and drag it to the
Trash. Turn off Drag to Switch Apps and the screen glow first, so the Dock and Claude Code settings go back to normal.

## Good to know

- **Updates:** once a day it asks GitHub for the latest version number and offers **Update to …** in the menu.
  Nothing about your Mac is sent.
- **The blue keyboard-and-mouse icon** in the menu bar (macOS 27.3+) is normal: macOS shows it for every app that
  watches key presses or clicks. The app only looks for its own shortcuts.
- The trackpad sliders and the skip use Apple's private frameworks, so a future macOS update could break them.
- Tiling only uses the main screen; some apps can't shrink to fit exactly.
- Log file: `~/Library/Logs/abels-mac-fix.log`

## What's in this repository

| Folder | What's inside |
|---|---|
| `Sources/App` | Starting up, the menu, Settings, shortcuts, updates and the trackpad sliders (`main.swift`) |
| `Sources/Trackpad` | Skipping in what's playing |
| `Sources/Windows` | Tiling, snapping, one-handed tiling, drag to switch apps, the Dock, Hold ⌘Q |
| `Sources/Finder` | Cut and paste, copying a file's path |
| `Sources/Sound` | Volume per app and per output, mic mute, Bluetooth with the lid closed |
| `Sources/Mouse` | Smooth scrolling, side buttons, reverse scrolling, the game fix |
| `Sources/Clipboard` | Clipboard history |
| `Sources/StayAwake` | Stay awake, waiting for tasks and coding agents, the screen glow |
| `install.sh`, `uninstall.sh` | The one-line install and uninstall |

## License

Free to use, share and change, as long as you keep the credit to Abel2932, say what you changed, and share it
under the same terms. **Selling it, or anything made with its code, is not allowed.** See [LICENSE](LICENSE).
