# Abel's Mac Fix

A small menu-bar app for MacBooks that adds the things macOS is missing: trackpad sliders, window tiling and
snapping, Finder cut and paste, a volume slider for every app, clipboard history, smooth mouse scrolling, back and
forward on the mouse's side buttons, a stay-awake switch and a Shift-scroll fix for games.

## What it does

Everything is switched on or off from the **menu-bar icon**; less-used options are under **Settings…**
(Command + ,). Each feature below says whether it's on when you first install the app.

### Trackpad sliders *(on)*

Hold **Option** and slide one finger along an edge of the trackpad. The normal macOS volume and brightness
pictures appear, just as if you'd pressed the F-keys.

| Where | Slide | Changes |
|---|---|---|
| Left edge | up / down | Screen brightness |
| Right edge | up / down | Volume |
| Bottom middle | left / right | Keyboard backlight |
| Top middle | left / right | Skip back / forward 5 seconds in what's playing (Music, Spotify, a video in the browser…) |

- The middle of the trackpad does nothing, so normal pointing and clicking with Option held still work.
- Two sliders in the menu change how it feels: **Size** makes the edge strips wider or narrower, **Speed** sets
  how far you slide for one step. While you drag either one, a small picture of the trackpad shows the strips.

### Window tiling and snapping *(on)*

| Shortcut | Does |
|---|---|
| **Option + Right Shift** | Fit every window on the screen; press again to put them all back |
| **Control + Option + ← / →** | Left / right half of the screen |
| **Control + Option + Return** | Fill the screen (without going into full screen) |
| **Control + Option + Command + ← / →** | Move the window to the previous / next screen, same size and place |

**Fit every window** arranges all open, not-minimised windows in an even grid on the main screen: two windows side
by side, four in a 2 × 2 grid, and so on. With exactly three windows, two are stacked on the left and the one you're
using gets the whole right half; click another of them and it swaps into the big spot. Press the shortcut again and
every window goes back to where it was. It can be turned off in Settings → Windows (**Fit all windows**).

The halves, fill and screen moves work on whichever screen the window is on and leave space for the menu bar and the
Dock. The **Window Snapping** switch in the menu turns these shortcuts off if another app already uses them.

### One-handed tiling *(off; in Settings → Windows)*

The Control + Option shortcuts need both hands. Turn on **One-handed tiling** in Settings (Windows tab), and the **right Option**
key, which sits right next to the arrow keys on a MacBook, does it with one hand: thumb on Right Option, finger on an
arrow.

| Shortcut | Does |
|---|---|
| **Right Option + ← / →** | Left / right half |
| **Right Option + ↑** | Fill the screen; press again to put the window back where it was |
| **Right Option + ↓** | Swap the two windows of a split screen |

- **Swap** only works when the window you're in fills one half and another window fills the other half. Grids,
  full-screen windows and free-floating windows are left alone. Windows open behind the two halves don't matter.
- **Fill** remembers the window's size and place, so the second press puts it back exactly, even into a half. A
  window that was already filling the screen goes back to a centred window two-thirds the size of the screen.
- **The side effect:** Option + arrow normally jumps the text cursor a word at a time. While this is on, the
  *right* Option key no longer does that; the *left* Option key still does. A short window explains this when you
  turn it on, and nothing changes until you click **Turn On**.
- The Control + Option shortcuts keep working alongside it.

### Drag to switch apps *(off)*

When you drag a file to another app, the window you need is often behind the one you're dragging from. Turn on
**Drag to Switch Apps** in the menu, and while you drag a file:

- rest it on another app's window, and that window comes to the front;
- rest it on a running app's icon in the Dock, and that app comes up, even if all its windows were hidden.

Then drop the file where you want it.

- The **Delay** slider under the switch sets how long you rest before it switches, from half a second (tortoise)
  to almost instantly (hare).
- Moving quickly across a window doesn't switch to it; it waits until you slow down over it. If you slow down over
  the wrong window on its way, that one comes up. A longer delay makes that rarer.
- Dragging an app onto the Dock adds it there as usual: the Dock icons don't switch while you drag an app.
- Normally, holding a file on a Dock icon makes macOS spread out that app's windows. While this is on, that's turned
  off, so the app just stays in front. The Dock restarts for a second when you switch this on or off, and minimized
  windows may open again. Switching it off puts the Dock back to normal.
- It only does anything while you're dragging a file. Dragging text, windows or anything else works as before.

### Dock and quitting *(off; in Settings → Windows)*

- **Click an app's Dock icon to hide it**: clicking the icon of the app you're using hides its windows, like the
  Windows taskbar. Click it again and they all come back. Dragging icons and the long-press menu work as before.
- **Instant Dock popup**: when the Dock is hidden (auto-hide, or in a full-screen app), it appears the moment the
  pointer reaches it instead of after half a second. In full screen, aim for the middle of the bottom edge. Your
  own Dock settings stay as they are; the Dock restarts for a moment when you switch this.
- **Hold ⌘Q to quit**: a quick Command + Q does nothing, so reaching for Command + W can't close a whole app by
  accident. Hold it and a small bar fills up; after half a second the app quits its own way (asking to save, etc.).

### Finder *(on; in Settings → Windows)*

- **Cut and paste files**: select files, press **Command + X**, open another folder and press **Command + V**: the
  files move there, like on Windows. While you rename a file or type in a search field, both keys edit text as
  usual. Only the files you cut are moved; anything you copied afterwards pastes normally.
- **Copy a file's path**: **Option + Command + P** copies the full path of the selected files, one per line. That
  shortcut used to show the path bar; **Show Path Bar** is still in Finder's View menu.

### Volume per app *(on; needs macOS 14.2 or later)*

The menu lists every app that's playing sound, each with its own **volume slider** and **output**: music in your
headphones at 30% and a call on the speakers at 80%, for example.

- An app left at 100% on the normal output isn't touched at all.
- An app sent to another output still follows the volume keys, so it never ends up silent or far too loud there.
- Your choices are remembered for each app. Turning **App Volume** off plays everything normally again and keeps
  your settings for next time.
- If Abel's Mac Fix quits, every app's sound goes straight back to normal.

### Volume per output *(on; in Settings → Mouse & Sound)*

macOS often switches from speakers to headphones at whatever volume you last had, sometimes far too loud. This
remembers the volume you used on each output and puts it back when you switch to it.

### Mic mute *(off)*

Turn on **Mic Mute** in the menu, and **Right Option + M** mutes every microphone on your Mac (the built-in one,
headphones, USB mics) for every app at once, so a call, a recording or a voice chat can't hear you. Press it again to
unmute. A note at the bottom of the screen shows **Mic muted** or **Mic on**.

- Some microphones (for example an iPhone used as a mic) can't be muted this way; the note tells you.
- While it's on, Right Option + M no longer types µ. The left Option key still does.
- Turning the switch off unmutes the mics.

### Bluetooth off with the lid closed *(off; in Settings → Mouse & Sound)*

Closing the lid turns Bluetooth off, so a closed Mac in your bag can't grab your headphones from your phone. Opening
the lid turns it back on, but only if this turned it off. With an external screen connected it's left alone, since a
closed Mac on a desk needs Bluetooth for its keyboard and mouse.

### Clipboard history *(on)*

Press **Option + Command + C** (again to close) to see your last **25** copied texts and images (up to 10 of them
images). Click one and it's on the clipboard again; the list closes so you can paste right away. An image copied as
a file in Finder still pastes as the file in Finder.

- Kept in memory only: never saved to disk and gone when the app quits.
- Passwords copied from password managers are skipped.
- Turn it off in the menu if you don't want any history.

### Mouse fixes *(in Settings → Mouse & Sound)*

These only touch a real mouse wheel and buttons; trackpad and Magic Mouse gestures are left alone.

- **Smooth scrolling** *(off)*: each wheel notch scrolls in small, smooth steps, with a gentle speed-up when you spin
  the wheel fast. It's skipped in games and while Command, Option or Control is held (zooming, etc.).
- **Side buttons go back and forward** *(on)*: the mouse's side buttons go back and forward in Finder, Safari,
  System Settings, the App Store and Music. Browsers like Chrome already do this themselves.
- **Reverse mouse scrolling** *(off)*: flips only the mouse wheel, so you can keep "natural" scrolling on the
  trackpad and normal scrolling on the mouse.
- **Shift-scroll fix in games** *(on)*: macOS turns Shift + wheel into sideways scrolling, so in games like Minecraft
  the hotbar stops working while you sneak or sprint. While a game is in front, the wheel scrolls normally with
  Shift held, and the game still sees Shift.

### Stay awake *(in the menu)*

Keeps the Mac awake, **even with the lid closed**: until you switch it off, or for **15 min, 30 min, 1 h, 2 h or 3 h**.

- It asks for your password once each time the app starts, because macOS only allows lid-closed awake system-wide.
  Changing the time or switching it off never asks again.
- It turns off by itself when the time is up, when the battery drops below **20%**, or when the app quits.
- Don't put the Mac in a bag while it's on: it can get hot.

### Stay awake until the task is done *(in Settings → Stay Awake)*

Pick apps (like Terminal or a coding app) under **Stay Awake While These Apps Run**. While they work, the Mac stays
awake, lid closed included. When they're done you choose what happens: **Keep awake**, **Let it sleep** or
**Sleep now**.

- An app counts as done after **10 quiet minutes**.
- With **Wait for downloads and Terminal** on, it also waits for downloads and running Terminal commands first.
- **Claude Code**, **Codex** and **Gemini CLI** can be connected (**Connect** under Coding Agents) to say exactly
  when they finish. Once connected, they keep the Mac awake whenever they're working, even with no apps picked.
- A Stay Awake time you picked by hand always wins: a finished task never cuts it short.

### Screen glow for coding agents *(off; in Settings → Stay Awake)*

Turn on **Glow around the screen** under Coding Agents. The edges of every screen pulse **red** when Claude Code needs your permission or asks you something, and glow
**yellow** for 2 minutes when an agent finishes. The glow goes away as soon as you switch to the app the agent runs
in. It only draws on top of the screen and never reads it, so it needs no Screen Recording permission. The menu's
**Hide Screen Glow** clears it by hand.

### Updates *(on; in Settings → Updates)*

Once a day the app asks GitHub for the latest version number. When there's a new one, **Update to …** appears in the
menu; one click downloads it, checks its signature and installs it. A changed or older download is never installed.
Nothing about your Mac is sent.

### Light on your Mac

About **12 MB** of memory when it starts and close to **0% CPU** while idle (measured on an Apple Silicon MacBook).
It only does work while you use a feature. Copying big screenshots raises its memory use, often to 50–100 MB,
because the clipboard history keeps the last 10 images; turning the clipboard history off avoids that.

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
  and side buttons. With one-handed tiling on, it also catches Right Option + arrow presses: only those four, never
  anything else you type. With mic mute on, it catches Right Option + M the same way. Drag to switch apps uses it to
  bring windows to the front.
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

If you use Drag to Switch Apps, turn it off in the menu before removing the app this way: that puts the Dock's own
setting back. (The Terminal command above does it for you.)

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
- **The blue keyboard-and-mouse icon in the menu bar** (macOS 27.3 and later): macOS shows it for every app that
  reads keyboard or mouse input, and lists Abel's Mac Fix there. That's expected: the Option + Right Shift shortcut,
  one-handed tiling, mic mute, drag to switch apps, the mouse fixes, the side buttons and the Dock-click option need to see those key presses and
  clicks. The app only looks for those exact keys and clicks, and never records or saves what you type. Turning
  those features off makes it read less, but as long as one of them is on, macOS keeps showing the app there.
- The update check only asks GitHub for the latest version number: no account, and nothing about your Mac is sent.
  Versions before 1.3.0 can't update themselves; download 1.3.0 once and later versions install with one click.
- An app whose volume you've changed plays through Abel's Mac Fix. If Abel's Mac Fix quits, its sound goes back
  to normal straight away. Safari's web pages are only routed while they're playing sound, so scrolling in Safari
  isn't affected; the first moment of a video can play at the normal volume before your setting kicks in.
- Log file: `~/Library/Logs/abels-mac-fix.log`

## License

Free to use, share and change, as long as you keep the credit to Abel2932, say what you changed, and share it
under the same terms. **Selling it, or anything made with its code, is not allowed.** See [LICENSE](LICENSE).
