import AppKit
import Carbon.HIToolbox

// A key combination: a key code plus Carbon modifiers (cmdKey, optionKey, controlKey, shiftKey).
struct Shortcut: Equatable {
    let code: Int, mods: Int

    init(_ code: Int, _ mods: Int) { self.code = code; self.mods = mods }

    init(event: NSEvent) {
        let f = event.modifierFlags
        self.init(Int(event.keyCode), (f.contains(.command) ? cmdKey : 0) | (f.contains(.option) ? optionKey : 0)
            | (f.contains(.control) ? controlKey : 0) | (f.contains(.shift) ? shiftKey : 0))
    }

    private static let names: [Int: String] = [
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Return: "↩", kVK_Delete: "⌫",
        kVK_ForwardDelete: "⌦", kVK_Space: "Space", kVK_Tab: "⇥", kVK_Escape: "⎋", kVK_Home: "↖", kVK_End: "↘",
        kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ANSI_KeypadEnter: "⌤",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
        kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
        kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]
    private var isFunctionKey: Bool { Self.names[code]?.range(of: #"^F\d+$"#, options: .regularExpression) != nil }

    // Letters are shown as the current keyboard layout types them.
    var label: String {
        (mods & controlKey != 0 ? "⌃" : "") + (mods & optionKey != 0 ? "⌥" : "") + (mods & shiftKey != 0 ? "⇧" : "")
            + (mods & cmdKey != 0 ? "⌘" : "") + (Self.names[code] ?? layoutChar(code)?.uppercased() ?? "key \(code)")
    }

    // A global shortcut is taken away from every app, so one modifier isn't enough (⌘C, or ⌥V typing @), except
    // with a function key.
    var isSafe: Bool {
        let count = [cmdKey, optionKey, controlKey, shiftKey].filter { mods & $0 != 0 }.count
        return isFunctionKey || (count >= 2 && mods & (cmdKey | controlKey) != 0)
    }

    var stored: [Int] { [code, mods] }
    init?(stored: Any?) {
        guard let a = stored as? [Int], a.count == 2 else { return nil }
        self.init(a[0], a[1])
    }
}

// Everything the app can be told to do. One list feeds the shortcuts, Quick Actions and the Shortcuts settings.
struct Command: Identifiable {
    enum Group: String, CaseIterable { case windows = "Windows", clipboard = "Clipboard", sound = "Sound", awake = "Stay Awake", app = "App" }
    let id: String, title: String, group: Group, symbol: String
    let preset: Shortcut?
    let run: () -> Void
    init(_ id: String, _ title: String, _ group: Group, _ symbol: String, _ preset: Shortcut? = nil, _ run: @escaping () -> Void) {
        self.id = id; self.title = title; self.group = group; self.symbol = symbol; self.preset = preset; self.run = run
    }
}

final class Commands: ObservableObject {
    static let shared = Commands()

    static var all: [Command] { fixed + Layouts.shared.commands }
    private static let fixed: [Command] = {
        let co = controlKey | optionKey
        func snap(_ id: String, _ title: String, _ symbol: String, _ s: Snap, _ code: Int, _ mods: Int? = nil) -> Command {
            Command(id, title, .windows, symbol, Shortcut(code, mods ?? co)) { WindowSnap.perform(s) }
        }
        return [
            snap("left", "Left Half", "rectangle.lefthalf.filled", .left, kVK_LeftArrow),
            snap("right", "Right Half", "rectangle.righthalf.filled", .right, kVK_RightArrow),
            snap("top", "Top Half", "rectangle.tophalf.filled", .top, kVK_UpArrow),
            snap("bottom", "Bottom Half", "rectangle.bottomhalf.filled", .bottom, kVK_DownArrow),
            snap("topLeft", "Top Left Quarter", "rectangle.inset.topleft.filled", .topLeft, kVK_ANSI_U),
            snap("topRight", "Top Right Quarter", "rectangle.inset.topright.filled", .topRight, kVK_ANSI_I),
            snap("bottomLeft", "Bottom Left Quarter", "rectangle.inset.bottomleft.filled", .bottomLeft, kVK_ANSI_J),
            snap("bottomRight", "Bottom Right Quarter", "rectangle.inset.bottomright.filled", .bottomRight, kVK_ANSI_K),
            snap("firstThird", "Left Third", "rectangle.leadingthird.inset.filled", .firstThird, kVK_ANSI_D),
            snap("centerThird", "Middle Third", "rectangle.split.3x1", .centerThird, kVK_ANSI_F),
            snap("lastThird", "Right Third", "rectangle.trailingthird.inset.filled", .lastThird, kVK_ANSI_G),
            Command("fill", "Fill the Screen (again to undo)", .windows, "rectangle.fill", Shortcut(kVK_Return, co)) { WindowSnap.toggleFill() },
            Command("center", "Centre the Window", .windows, "rectangle.center.inset.filled", Shortcut(kVK_ANSI_C, co)) { WindowSnap.centre() },
            Command("restore", "Put the Window Back", .windows, "arrow.uturn.backward", Shortcut(kVK_Delete, co)) { WindowSnap.restore() },
            snap("prevScreen", "Move to the Previous Screen", "arrow.left.to.line", .prevScreen, kVK_LeftArrow, co | cmdKey),
            snap("nextScreen", "Move to the Next Screen", "arrow.right.to.line", .nextScreen, kVK_RightArrow, co | cmdKey),
            Command("swap", "Swap the Two Halves", .windows, "arrow.left.arrow.right") { WindowSnap.swapHalves() },
            Command("tile", "Fit All Windows (again to undo)", .windows, "rectangle.grid.2x2") { toggleTiling() },
            Command("saveLayout", "Save Windows as a Layout…", .windows, "rectangle.3.group") { Layouts.shared.saveAs() },

            Command("clipboard", "Clipboard History", .clipboard, "doc.on.clipboard", Shortcut(kVK_ANSI_C, cmdKey | optionKey)) { ClipboardWindow.toggle() },
            Command("plain", "Remove Formatting From the Clipboard", .clipboard, "textformat") { Clipboard.shared.makePlain() },

            Command("mic", "Mute or Unmute the Microphone", .sound, "mic.slash") { MicMute.toggle() },

            Command("awakeOn", "Stay Awake Until Turned Off", .awake, "cup.and.saucer") { StayAwake.command(StayAwake.untilTurnedOff) },
            Command("awakeHour", "Stay Awake for 1 Hour", .awake, "clock") { StayAwake.command(60) },
            Command("awakeOff", "Let the Mac Sleep Again", .awake, "moon.zzz") { StayAwake.command(nil) },

            Command("quick", "Quick Actions", .app, "command", Shortcut(kVK_ANSI_P, co)) { QuickActions.toggle() },
            Command("trackpad", "Turn Trackpad Sliders On or Off", .app, "rectangle.and.hand.point.up.left") {
                trackpadOn.toggle(); Pref.set(trackpadOn, "trackpadOn"); HUD.show("Trackpad sliders \(trackpadOn ? "on" : "off")")
                SettingsModel.shared.objectWillChange.send()
            },
            Command("settings", "Settings", .app, "gearshape") { SettingsWindow.show() },
            Command("setup", "Setup and Permissions", .app, "checklist") { SetupWindow.show() },
        ]
    }()

    @Published private(set) var refused = Set<String>()  // commands whose shortcut macOS wouldn't give us
    @Published private(set) var recording: String?       // the command waiting for a new shortcut
    @Published private(set) var message = ""
    private var ids: [UInt32] = []
    private var monitor: Any?

    // Only changed shortcuts are saved; an empty list means "no shortcut".
    static func resolve(_ c: Command, _ saved: [String: Any]) -> Shortcut? {
        guard let entry = saved[c.id] else { return c.preset }
        return Shortcut(stored: entry)
    }
    private var saved: [String: Any] { Pref.d.dictionary(forKey: "shortcuts") ?? [:] }
    func shortcut(_ c: Command) -> Shortcut? { Self.resolve(c, saved) }
    func isChanged(_ c: Command) -> Bool { saved[c.id] != nil }
    var anyChanged: Bool { !saved.isEmpty }

    // Registers every shortcut again. None while one is being recorded, or the old one would fire instead.
    func apply() {
        ids.forEach(HotKeys.unregister)
        ids = []
        guard recording == nil else { return }
        var bad = Set<String>()
        for c in Self.all where c.group != .windows || WindowSnap.enabled {
            guard let s = shortcut(c) else { continue }
            if let id = HotKeys.register(s.code, s.mods, c.run) { ids.append(id) }
            else { bad.insert(c.id); print("shortcut \(s.label) (\(c.title)) is taken by another app") }
        }
        if bad != refused { refused = bad }
    }

    func set(_ s: Shortcut?, for c: Command) {
        var all = saved
        all[c.id] = s == c.preset ? nil : (s?.stored ?? [])
        Pref.set(all.isEmpty ? nil : all, "shortcuts")
        objectWillChange.send()
        apply()
    }
    func reset(_ c: Command) {
        if let p = c.preset, let other = Self.all.first(where: { $0.id != c.id && shortcut($0) == p }) {
            message = "\(p.label) is now used by “\(other.title)”."; return
        }
        set(c.preset, for: c)
    }
    func layoutsChanged() { objectWillChange.send(); apply() }
    func resetAll() { Pref.set(nil, "shortcuts"); message = ""; objectWillChange.send(); apply() }

    // Waits for the next key press in the settings window. Esc cancels, Delete removes the shortcut.
    func record(_ c: Command) {
        stopRecording()
        message = ""; recording = c.id
        apply()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            self?.recorded(Shortcut(event: e), for: c); return nil
        }
    }
    private func recorded(_ s: Shortcut, for c: Command) {
        if s.mods == 0, s.code == kVK_Escape { stopRecording(); return }
        if s.mods == 0, s.code == kVK_Delete { stopRecording(); set(nil, for: c); return }
        guard s.isSafe else { message = "Use at least two of ⌃ ⌥ ⇧ ⌘, including ⌃ or ⌘."; return }
        if let other = Self.all.first(where: { $0.id != c.id && shortcut($0) == s }) {
            message = "\(s.label) is already used by “\(other.title)”."; return
        }
        stopRecording(); set(s, for: c)
    }
    func stopRecording() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        guard recording != nil else { return }
        recording = nil; message = ""; apply()
    }
}
