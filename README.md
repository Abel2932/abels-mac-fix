# Abel's Mac Fix

A small menu-bar app for MacBooks that adds the things macOS is missing: trackpad sliders, window tiling and
snapping, a volume slider for every app, clipboard history, a stay-awake switch and a Shift-scroll fix for games.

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

**Window snapping**: works on the window you're using, on whichever screen it's on.

| Shortcut | Does |
|---|---|
| **Control + Option + ← / →** | Left / right half |
| **Control + Option + Return** | Fill the screen |
| **Control + Option + Command + ← / →** | Move to the previous / next screen |

**Volume per app**: every app that's playing sound gets its own volume slider and its own output, so music can
go to your headphones while a call stays on the speakers. Every output you use follows the Mac's volume, so the
volume keys still control everything. When only one app is playing, its slider is the Mac's volume slider.
The **App Volume** switch turns it all off (every app plays normally again) without forgetting your settings.
Needs macOS 14.2 or later.

**Clipboard history**: your last 25 copied texts. Press **Option + Command + C** to open the window, click an
entry to copy it again. It's kept in memory only (never saved to disk), it skips passwords that password
managers mark as secret, and **Clear** empties it.

**Reverse mouse scrolling** (in Settings): macOS uses one scroll direction for the trackpad and the mouse, so
natural scrolling on the trackpad makes a mouse wheel scroll backwards. This flips only the mouse wheel; the
trackpad and Magic Mouse keep the direction set in System Settings.

**Game Shift-scroll fix**: macOS turns Shift + mouse wheel into a sideways scroll, so in games where Shift is
sneak or sprint (like Minecraft) the hotbar scrolls the wrong way while you hold it. While a game is in front,
the wheel keeps scrolling up and down. Other apps and the trackpad aren't affected.

**Stay awake**: keeps the Mac awake for 15 or 30 minutes, 1, 2 or 3 hours, even with the lid closed, so long
downloads, builds or other jobs keep running. With the lid closed it needs your password once each time the app
starts (not again for every task or timer), and turns itself off
when the time is up, below 20% battery, or when the app quits. If the lid is already closed then, the Mac goes
to sleep. Don't put the Mac in a bag while it's on.

**Stay awake until the task is done**: in **Settings**, choose apps (like Terminal or a coding app). While one is
open, the Mac stays awake, and once its task is finished it lets the Mac sleep, or puts it to sleep straight
away. Before that it waits for downloads and Terminal commands to finish. Works with the lid closed too if you
turn that on. Apps count as done after 10 quiet minutes. Coding agents can say exactly when they finish:
click **Connect** next to **Claude Code**, **Codex** or **Gemini CLI** (this adds a small hook to that tool's
settings and keeps a copy of the old file next to it). A time you pick in the menu always wins: a finished task
never ends it early.

**Updates**: once a day the app checks GitHub for a newer version. When there is one, the menu shows **Update to…**:
one click downloads it, checks that it really comes from this project (every release is signed), and restarts the
app. Turn the daily check off in **Settings → Updates**. After an update macOS asks for the permissions again.

Everything can be turned on or off, and the trackpad zones resized, from the **menu-bar icon**. Less-used options
are under **Settings…** (Command + ,).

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
- **Accessibility**, to change brightness, volume and backlight, tile and snap windows and fix mouse scrolling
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
- Window tiling only uses the main screen (snapping works on every screen). Some apps have a minimum window size
  and may not shrink to fit exactly.
- Codex asks you to review and trust new hooks before it runs them.
- The update check only asks GitHub for the latest version number: no account, and nothing about your Mac is sent.
  Versions before 1.3.0 can't update themselves; download 1.3.0 once and later versions install with one click.
- An app whose volume you've changed plays through Abel's Mac Fix. If Abel's Mac Fix quits, its sound goes back
  to normal straight away. Safari's web pages are only routed while they're playing sound, so scrolling in Safari
  isn't affected; the first moment of a video can play at the normal volume before your setting kicks in.
- Log file: `~/Library/Logs/abels-mac-fix.log`

## License

Free to use, share and change, as long as you keep the credit to Abel2932, say what you changed, and share it
under the same terms. **Selling it, or anything made with its code, is not allowed.** See [LICENSE](LICENSE).
