import AppKit
import Carbon.HIToolbox

// Saved layouts: remembers which apps have a window where, and puts them all back there with one shortcut.
// Only the app and the place of each window are saved, never what the window is called or shows.
struct Layout: Codable, Identifiable, Equatable {
    struct Spot: Codable, Equatable {
        let app: String      // bundle identifier
        let screen: String   // which display it was on
        let x, y, w, h: Double  // parts of that screen's usable area, so it still fits when the resolution changes
    }
    let id: String
    var name: String
    var slot: Int?       // 1...9: its shortcut is Control + Option + that number, unless changed in Settings
    var spots: [Spot]    // front to back
}

final class Layouts: ObservableObject {
    static let shared = Layouts()
    @Published private(set) var all: [Layout] = Pref.d.data(forKey: "layouts").flatMap { try? JSONDecoder().decode([Layout].self, from: $0) } ?? []
    static var opensApps = Pref.bool("layoutsOpenApps", default: true) { didSet { Pref.set(opensApps, "layoutsOpenApps") } }

    private func store(_ new: [Layout]) {
        all = new
        Pref.set(new.isEmpty ? nil : try? JSONEncoder().encode(new), "layouts")
        Commands.shared.layoutsChanged()
    }

    // ---- as commands, so they're in Quick Actions and can get their own shortcut ----
    private static let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
    static func shortcut(slot: Int?) -> Shortcut? {
        slot.flatMap { digits.indices.contains($0 - 1) ? Shortcut(digits[$0 - 1], controlKey | optionKey) : nil }
    }
    static func command(_ l: Layout) -> Command {
        Command("layout." + l.id, "Layout: " + l.name, .windows, "rectangle.3.group", shortcut(slot: l.slot)) { Layouts.shared.use(l.id) }
    }
    var commands: [Command] { all.map(Self.command) }

    // ---- saving ----
    // What's open right now, front to back. Minimized, hidden and full-screen windows aren't part of it.
    static func capture() -> [Layout.Spot] {
        WindowSnap.frontToBack(movableWindows().filter { !isFullScreen($0) }.compactMap { w in frameOf(w).map { (window: w, frame: $0) } })
            .compactMap { w, frame in
                var pid: pid_t = 0
                guard AXUIElementGetPid(w, &pid) == .success, let app = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier,
                      let screen = WindowSnap.screen(of: frame) else { return nil }
                return spot(app: app, frame, on: screenID(screen), area: WindowSnap.area(screen))
            }
    }
    static func spot(app: String, _ f: CGRect, on screen: String, area a: CGRect) -> Layout.Spot {
        .init(app: app, screen: screen, x: (f.minX - a.minX) / a.width, y: (f.minY - a.minY) / a.height, w: f.width / a.width, h: f.height / a.height)
    }
    static func rect(_ s: Layout.Spot, in a: CGRect) -> CGRect {
        CGRect(x: (a.minX + s.x * a.width).rounded(), y: (a.minY + s.y * a.height).rounded(), width: (s.w * a.width).rounded(), height: (s.h * a.height).rounded())
    }

    // Asks for a name, then saves the windows as they were before the question came up.
    func saveAs() {
        guard AXIsProcessTrusted() else { HUD.show("Allow Accessibility first", red: true); return }
        let spots = Self.capture(), before = NSWorkspace.shared.frontmostApplication
        guard !spots.isEmpty else { HUD.show("No windows to save"); return }
        defer { before?.activate(options: []) }
        guard let name = Self.askName("Save this layout", "Remembers where your \(spots.count) open window\(spots.count == 1 ? " is" : "s are"), so one shortcut puts everything back.", "Save") else { return }
        if let old = all.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            guard Self.confirm("Replace “\(old.name)”?", "It will remember your windows as they are now instead.", "Replace") else { return }
            replace(old.id, with: spots); return
        }
        let used = Commands.all.compactMap { Commands.shared.shortcut($0) }
        let slot = (1...9).first { n in !all.contains { $0.slot == n } && !used.contains { $0 == Self.shortcut(slot: n) } }
        let new = Layout(id: UUID().uuidString, name: name, slot: slot, spots: spots)
        store(all + [new])
        HUD.show("Saved “\(name)”" + (Self.shortcut(slot: slot).map { " · " + $0.label } ?? ""))
    }

    // Remember the windows as they are now under the same name and shortcut.
    func update(_ id: String) {
        guard AXIsProcessTrusted() else { HUD.show("Allow Accessibility first", red: true); return }
        let spots = Self.capture()
        guard !spots.isEmpty else { HUD.show("No windows to save"); return }
        guard let l = all.first(where: { $0.id == id }),
              Self.confirm("Replace “\(l.name)”?", "It will remember your windows as they are now instead.", "Replace") else { return }
        replace(id, with: spots)
    }
    private func replace(_ id: String, with spots: [Layout.Spot]) {
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        var new = all; new[i].spots = spots
        store(new)
        HUD.show("Saved “\(new[i].name)”")
    }
    func rename(_ id: String) {
        guard let i = all.firstIndex(where: { $0.id == id }), let name = Self.askName("Rename “\(all[i].name)”", "", "Rename", all[i].name) else { return }
        guard !all.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { HUD.show("That name is taken", red: true); return }
        var new = all; new[i].name = name
        store(new)
    }
    func delete(_ id: String) {
        guard let l = all.first(where: { $0.id == id }), Self.confirm("Delete “\(l.name)”?", "Your windows stay as they are.", "Delete") else { return }
        let c = Self.command(l)
        Commands.shared.set(c.preset, for: c)  // forget a changed shortcut too
        store(all.filter { $0.id != id })
    }

    private static func confirm(_ title: String, _ text: String, _ button: String) -> Bool {
        let a = NSAlert()
        a.messageText = title; a.informativeText = text
        a.addButton(withTitle: button); a.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        return a.runModal() == .alertFirstButtonReturn
    }
    private static func askName(_ title: String, _ text: String, _ button: String, _ now: String = "") -> String? {
        let a = NSAlert(), field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        a.messageText = title; a.informativeText = text
        field.stringValue = now; field.placeholderString = "Work"
        field.setAccessibilityLabel("Name")
        a.accessoryView = field
        a.addButton(withTitle: button); a.addButton(withTitle: "Cancel")
        a.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        let name = String(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        return name.isEmpty ? nil : name
    }

    // ---- using ----
    private typealias Moved = (window: AXUIElement, before: CGRect, placed: CGRect)
    private var last: (id: String, windows: [Moved])?  // for "again to undo"
    private var waiting: Timer?

    // Puts every window of the layout in its place and in front. Pressed again while you're still in it and nothing
    // was moved, minimized or closed since, the windows go back to where they were.
    func use(_ id: String) {
        guard AXIsProcessTrusted() else { HUD.show("Allow Accessibility first", red: true); return }
        guard let layout = all.first(where: { $0.id == id }) else { return }
        waiting?.invalidate(); waiting = nil
        if tiled { savedFrames = []; tiled = false; updateFocusTimer() }  // these places replace the grid
        if let l = last, l.id == id, let f = focusedWindow(), l.windows.contains(where: { CFEqual($0.window, f) }),
           l.windows.allSatisfy({ w in !Self.flag(w.window, kAXMinimizedAttribute) && frameOf(w.window).map { WindowSnap.near($0, w.placed) } ?? false }) {
            l.windows.forEach { WindowSnap.putBack($0.window, $0.before) }
            last = nil
            HUD.show("Windows put back"); return
        }
        last = (id, [])
        HUD.show(layout.name)

        var missing: [String] = []
        for app in Self.apps(of: layout) where !place(app, layout, final: false) {
            // Not running, or running without a window. Opening it gives it one.
            guard Self.opensApps, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { continue }
            let how = NSWorkspace.OpenConfiguration()
            how.activates = false
            NSWorkspace.shared.openApplication(at: url, configuration: how)
            missing.append(app)
        }
        bringForward(layout)
        guard !missing.isEmpty else { finish(); return }
        // Apps that are still starting are placed as soon as their windows appear, for up to 15 seconds.
        let end = Date().addingTimeInterval(15)
        waiting = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let late = Date() > end
            let ready = missing.filter { self.place($0, layout, final: late) }
            missing.removeAll(where: ready.contains)
            if !ready.isEmpty { self.bringForward(layout) }
            if missing.isEmpty || late { t.invalidate(); self.waiting = nil; self.finish() }
        }
    }
    // Nothing had to move: then there's nothing to undo either.
    private func finish() {
        if let l = last, l.windows.allSatisfy({ WindowSnap.near($0.before, $0.placed) }) { last = nil }
    }

    // Places one app's windows. False if it has no window to place yet.
    private func place(_ app: String, _ layout: Layout, final: Bool) -> Bool {
        let targets = layout.spots.filter { $0.app == app }.compactMap(Self.target)
        let windows = Self.windows(of: app, atLeast: targets.count)
        guard !windows.isEmpty else { return false }
        for (target, i) in zip(targets, Self.match(targets, windows.map(\.frame))) {
            guard let i, let (before, placed) = WindowSnap.put(windows[i].window, at: target) else { continue }
            last?.windows.append((windows[i].window, before, placed))
        }
        return true
    }

    // Which window goes to which place: one that's already there stays, the others follow in order.
    static func match(_ targets: [CGRect], _ windows: [CGRect]) -> [Int?] {
        var free = Array(windows.indices)
        var result: [Int?] = targets.map { t in
            guard let k = free.firstIndex(where: { WindowSnap.near(windows[$0], t) }) else { return nil }
            return free.remove(at: k)
        }
        for i in result.indices where result[i] == nil && !free.isEmpty { result[i] = free.removeFirst() }
        return result
    }

    private static func apps(of l: Layout) -> [String] {
        l.spots.reduce(into: []) { if !$0.contains($1.app) { $0.append($1.app) } }
    }

    // An app's windows, frontmost first. Shows a hidden app, and brings minimized windows back if there are too few.
    private static func windows(of app: String, atLeast count: Int) -> [(window: AXUIElement, frame: CGRect)] {
        guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: app).first(where: { $0.activationPolicy == .regular }) else { return [] }
        if running.isHidden { running.unhide() }
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(running.processIdentifier), kAXWindowsAttribute as CFString, &ref) == .success,
              let all = ref as? [AXUIElement] else { return [] }
        let minimized = { (w: AXUIElement) in flag(w, kAXMinimizedAttribute) }
        let standard = all.filter { w in
            var subrole: CFTypeRef?
            AXUIElementCopyAttributeValue(w, kAXSubroleAttribute as CFString, &subrole)
            // A minimized window can report another kind while it's in the Dock.
            return !isFullScreen(w) && ((subrole as? String) == "AXStandardWindow" || minimized(w))
        }
        var use = standard.filter { !minimized($0) }
        for w in standard where use.count < count && minimized(w) {
            AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            use.append(w)
        }
        return use.compactMap { w in frameOf(w).map { (w, $0) } }
    }
    private static func flag(_ w: AXUIElement, _ name: String) -> Bool {
        var ref: CFTypeRef?
        AXUIElementCopyAttributeValue(w, name as CFString, &ref)
        return ref as? Bool == true
    }
    private static func isFullScreen(_ w: AXUIElement) -> Bool { flag(w, "AXFullScreen") }

    // Back to front, so the window that was in front when saving ends up in front again.
    private func bringForward(_ layout: Layout) {
        guard let placed = last?.windows, !placed.isEmpty else { return }
        for app in Self.apps(of: layout).reversed() {
            guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: app).first(where: { $0.activationPolicy == .regular }) else { continue }
            let pid = running.processIdentifier
            let mine = placed.filter { var p: pid_t = 0; AXUIElementGetPid($0.window, &p); return p == pid }
            guard !mine.isEmpty else { continue }
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            mine.reversed().forEach { AXUIElementPerformAction($0.window, kAXRaiseAction as CFString) }
        }
    }

    // ---- screens ----
    static func screenID(_ s: NSScreen) -> String {
        guard let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let id = CGDisplayCreateUUIDFromDisplayID(n)?.takeRetainedValue() else { return s.localizedName }
        return CFUUIDCreateString(nil, id) as String
    }
    // A screen that isn't connected now: its windows go to the main one.
    private static func target(_ s: Layout.Spot) -> CGRect? {
        (NSScreen.screens.first { screenID($0) == s.screen } ?? NSScreen.screens.first).map { rect(s, in: WindowSnap.area($0)) }
    }
}
