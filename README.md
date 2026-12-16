# Abel's Mac Fix

A small menu-bar app for MacBooks that adds the things macOS is missing: trackpad sliders, window tiling and
snapping, Finder cut and paste, a volume slider for every app, clipboard history, smooth mouse scrolling, back and
forward on the mouse's side buttons, a stay-awake switch and a Shift-scroll fix for games.

## What it does

**Trackpad sliders**: hold **Option** and slide one finger on the trackpad.

| Where | Slide | Changes |
|---|---|---|
| Left edge | up / down | Screen brightness |
| Right edge | up / down | Volume |
| Bottom middle | left / right | Keyboard backlight |
| Top middle | left / right | Skip back / forward 5 seconds in what's playing |

**Windows**

| Shortcut | Does |
|---|---|
| **Option + Right Shift** | Fit all windows on the screen (press again to undo) |
| **Control + Option + ← / →** | Left / right half |
| **Control + Option + Return** | Fill the screen |
| **Control + Option + Command + ← / →** | Move to the previous / next screen |

**One-handed tiling** (off by default; switch it on in the menu): hold the **right Option** key, which sits next to
the arrow keys, and press an arrow with the same hand.

| Shortcut | Does |
|---|---|
| **Right Option + ← / →** | Left / right half |
| **Right Option + ↑** | Fill the screen; press again to put it back |
| **Right Option + ↓** | Swap the two windows of a split screen |

While it's on, the right Option key no longer jumps between words in text (Option + arrow); the left Option key
still does, and the Control + Option shortcuts keep working.

Optional (in Settings): click the Dock icon of the app you're using to hide its windows, like the Windows taskbar.
Click it again to bring them back.

Also optional (in Settings): **hold Command + Q** for half a second to quit, so a quick press can't close an app by
accident, and an **instant Dock**: the hidden Dock appears the moment the pointer reaches it (in full screen, aim for
the middle of the bottom edge).

**Finder**: **Command + X**, then **Command + V** in another folder moves the files. **Option + Command + P** copies
the full path of the selected files (Show Path Bar stays in Finder's View menu).

**Volume per app**: a volume slider and output for every app playing sound, e.g. music in your headphones and a
call on the speakers. Needs macOS 14.2 or later.

**Volume per output**: switching to headphones or speakers puts back the volume you last used on them, so
headphones don't start at full blast.

**Bluetooth off with the lid closed** (in Settings): a closed Mac in your bag can't grab your headphones from your
phone. Bluetooth comes back on when you open the lid, and stays on while an external screen is connected.

**Clipboard history**: your last 25 copied texts and images (up to 10 images), on **Option + Command + C**. Kept in
memory only, and passwords from password managers are skipped.

**Mouse fixes**: smooth scrolling for mouse wheels, with a gentle speed-up when you spin the wheel fast (in
Settings). The side buttons go back and forward in Finder, Safari, System Settings, the App Store and Music
(browsers like Chrome already do this themselves). Reverse the mouse wheel without changing the trackpad (in
Settings), and stop Shift + wheel scrolling sideways in games like Minecraft.

**Stay awake**: until you turn it off, or for 15 minutes up to 3 hours, even with the lid closed (asks for your
password once per app launch). It turns off when you switch it off or the time is up, below 20% battery or when the
app quits. Don't put the Mac in a bag while it's on.

**Stay awake until the task is done**: in Settings, pick apps (like Terminal or a coding app). The Mac stays awake
while they work, even with the lid closed, waits for downloads and Terminal commands, then sleeps. **Claude Code**,
**Codex** and **Gemini CLI** can be connected to say exactly when they're done; once connected, they keep the Mac
awake whenever they're working, even with no apps picked.

**Screen glow for coding agents**: turn it on in Settings and the edges of the screen pulse **red** when Claude
Code needs your permission or asks you something, and glow **yellow** for 2 minutes when an agent finishes. It
only draws on top of the screen and never records it, so it needs no Screen Recording permission.

**Updates**: a daily check, and one click installs a new signed version (turn it off in Settings).

**Light on your Mac**: about **12 MB** of memory when it starts and close to **0% CPU** while idle (measured on an
Apple Silicon MacBook). It only does work while you use a feature. Copying big screenshots raises its memory use, often
to 50–100 MB, because the clipboard history keeps the last 10 images; turning the clipboard history off avoids that.

Everything is turned on or off from the **menu-bar icon**; less-used options are under **Settings…** (Command + ,).

## Install

Works on macOS 13 Ventura or later, on Apple Silicon and Intel Macs.

**Virus check:** version 1.6.0 was scanned on VirusTotal and **none of the 64 antivirus engines flagged it**.
See the [full VirusTotal report](https://www.virustotal.com/gui/file/e5ab420cbedd1ba4556e6ec768fd4016f41e445c5e4dee03487d279258ccdef9);
its SHA-256 matches the one in the [1.6.0 release notes](https://github.com/Abel2932/abels-mac-fix/releases/tag/v1.6.0).

![VirusTotal: 0 of 64 security vendors flagged Abel's Mac Fix 1.6.0](images/virustotal-1.6.0.png)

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
- **Accessibility**, to change brightness, volume and backlight, tile, snap and hide windows, and fix mouse scrolling
  (with one-handed tiling on, also to catch Right Option + arrow presses: only those four, never anything else you type)
  and side buttons
- **Input Monitoring**, for the Option + Right Shift shortcut
- **System Audio Recording** (macOS asks the first time you change an app's volume), so it can turn that
  app's sound up or down. Nothing is recorded or saved.
- **Bluetooth** (macOS asks when you turn on "Bluetooth off with the lid closed"), so it can switch Bluetooth off
  and on. It doesn't connect to or scan for any device.

It adds itself to **Login Items** so it starts at every login.

Updating to a new version asks for the permissions again.

## Uninstall

```sh
curl -fsSL https://raw.githubusercontent.com/Abel2932/abels-mac-fix/main/uninstall.sh | sh
```

Or: choose **Quit Abel's Mac Fix** from the menu-bar icon, turn it off in
**System Settings → General → Login Items**, and drag it from Applications to the Trash.

If you use the screen glow, turn it off in Settings first: that removes its hooks from Claude Code's settings.

## Notes

- Reads the trackpad through Apple's private MultitouchSupport framework, and skips in videos and music through the
  private MediaRemote framework, so a future macOS update could break them.
- Window tiling only uses the main screen (snapping works on every screen). Some apps have a minimum window size
  and may not shrink to fit exactly.
- Connecting a coding tool adds a small hook to its settings file and keeps a copy of the old file next to it.
  Other apps count as done after 10 quiet minutes. A Stay Awake time picked in the menu is never cut short.
- Codex asks you to review and trust new hooks before it runs them.
- The screen glow adds a few hooks to Claude Code's settings (turning it off removes them). Sessions that were already
  open pick them up after a restart. Codex and Gemini CLI only get the yellow glow. The menu's **Hide Screen Glow**
  clears it; a red glow also clears itself after 15 minutes.
- After an update, macOS asks for Accessibility and Input Monitoring again.
- The update check only asks GitHub for the latest version number: no account, and nothing about your Mac is sent.
  Versions before 1.3.0 can't update themselves; download 1.3.0 once and later versions install with one click.
- An app whose volume you've changed plays through Abel's Mac Fix. If Abel's Mac Fix quits, its sound goes back
  to normal straight away. Safari's web pages are only routed while they're playing sound, so scrolling in Safari
  isn't affected; the first moment of a video can play at the normal volume before your setting kicks in.
- Log file: `~/Library/Logs/abels-mac-fix.log`

## License

Free to use, share and change, as long as you keep the credit to Abel2932, say what you changed, and share it
under the same terms. **Selling it, or anything made with its code, is not allowed.** See [LICENSE](LICENSE).
