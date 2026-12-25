import AppKit

// Runs a closure from a menu item or control.
final class Action: NSObject {
    let run: (Any?) -> Void
    init(_ run: @escaping (Any?) -> Void) { self.run = run }
    @objc func fire(_ sender: Any?) { run(sender) }
}

func openPrivacySettings(_ pane: String) {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
}

// The menu-bar icon. The menu is rebuilt every time it opens, so lists (apps, clipboard) are current.
final class MenuBar: NSObject, NSMenuDelegate {
    static let shared = MenuBar()
    private var item: NSStatusItem?
    private var actions: [Action] = []  // keeps menu targets alive until the next rebuild

    func install() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.icon()
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        self.item = item
        refreshIcon()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.refreshIcon() }
        timer.tolerance = 3
        RunLoop.main.add(timer, forMode: .common)
    }

    // The icon tells what's going on: a trackpad normally, a cup
    // means the Mac is being kept awake, and a crossed-out microphone that it's muted.
    private var shown = ""
    func refreshIcon() {
        let now = MicMute.isMuted() ? "mic.slash.fill" : StayAwake.until != nil ? "cup.and.saucer.fill" : "pad"
        guard now != shown else { return }
        shown = now
        item?.button?.image = now == "pad" ? Self.icon() : NSImage(systemSymbolName: now,
            accessibilityDescription: now == "mic.slash.fill" ? "Abel's Mac Fix, microphone muted" : "Abel's Mac Fix, staying awake")
    }
    func menuDidClose(_ menu: NSMenu) { refreshIcon() }

    // A little trackpad with its three zones, drawn as a template so it follows the menu bar's light/dark look.
    static func icon() -> NSImage {
        let img = NSImage(size: NSSize(width: 20, height: 15), flipped: false) { _ in
            let pad = NSRect(x: 1, y: 1, width: 18, height: 13)
            let outline = NSBezierPath(roundedRect: pad.insetBy(dx: 0.75, dy: 0.75), xRadius: 3, yRadius: 3)
            outline.lineWidth = 1.5
            NSColor.black.set()
            outline.stroke()
            // the zones, as in the settings picture: strips down both sides, a band along the bottom
            NSBezierPath(roundedRect: NSRect(x: 3.5, y: 3.5, width: 2, height: 8), xRadius: 1, yRadius: 1).fill()
            NSBezierPath(roundedRect: NSRect(x: 14.5, y: 3.5, width: 2, height: 8), xRadius: 1, yRadius: 1).fill()
            NSBezierPath(roundedRect: NSRect(x: 6.5, y: 3.5, width: 7, height: 2), xRadius: 1, yRadius: 1).fill()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Abel's Mac Fix"
        return img
    }

    // From the top: anything that needs attention, Quick Actions, the main switches, where to put the window you're
    // using, sound, staying awake, and the rest. Finer options are in Settings.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        actions.removeAll()
        addAlerts(menu)

        let pill = SearchPill(NSRect(x: 12, y: 5, width: Self.rowWidth - 24, height: 30), keys: Self.keys("quick"))
        pill.onClick = { [weak menu] in Self.closing(menu) { QuickActions.toggle() } }
        menu.addItem(Self.row(height: 40, [pill]))

        addTiles(menu)
        menu.addItem(.separator())
        addPositions(menu)
        addAppVolume(menu)
        menu.addItem(.separator())
        addStayAwake(menu)
        menu.addItem(.separator())
        addClipboard(menu)
        addTrackpad(menu)
        if AgentGlow.shared.state != .off { add(menu, "Hide Screen Glow", "light.beacon.max") { AgentGlow.shared.dismiss() } }
        if let version = Updater.shared.available { add(menu, "Update to \(version)…", "arrow.down.circle") { Updater.shared.install() } }
        #if DEV
        Dev.addMenuItems({ title, run in _ = self.add(menu, title) { run() } }, slider: { title, value, icons, changed in
            menu.addItem(self.sliderRow(title, value: value, icons: icons, changed))
        })
        #endif
        menu.addItem(.separator())
        add(menu, "Settings…", "gearshape") { SettingsWindow.show() }.keyEquivalent = ","
        add(menu, "Quit Abel's Mac Fix", "power") { NSApp.terminate(nil) }.keyEquivalent = "q"
    }

    private static func keys(_ id: String) -> String {
        Commands.all.first { $0.id == id }.flatMap { Commands.shared.shortcut($0)?.label } ?? ""
    }

    // Closes the menu, then acts once the app you were in has the keyboard back.
    private static func closing(_ menu: NSMenu?, _ run: @escaping () -> Void) {
        menu?.cancelTracking()
        DispatchQueue.main.async(execute: run)
    }

    private static func row(height: CGFloat, _ views: [NSView]) -> NSMenuItem {
        let v = NSView(frame: NSRect(x: 0, y: 0, width: rowWidth, height: height))
        views.forEach(v.addSubview)
        let mi = NSMenuItem()
        mi.view = v
        return mi
    }

    private func addAlerts(_ menu: NSMenu) {
        func alert(_ text: String, _ action: String, _ run: @escaping () -> Void) {
            let r = AlertRow(NSRect(x: 12, y: 3, width: Self.rowWidth - 24, height: 30), text, action)
            r.onClick = { [weak menu] in Self.closing(menu, run) }
            menu.addItem(Self.row(height: 36, [r]))
        }
        if !AXIsProcessTrusted() { alert("Accessibility is off", "Allow…") { openPrivacySettings("Privacy_Accessibility") } }
        if !CGPreflightListenEventAccess() { alert("Input Monitoring is off", "Allow…") { openPrivacySettings("Privacy_ListenEvent") } }
    }

    // The main switches, two rows of three. The menu stays open while they're used.
    private func addTiles(_ menu: NSMenu) {
        let gap: CGFloat = 8, w = (Self.rowWidth - 24 - 2 * gap) / 3, h: CGFloat = 54
        typealias T = (name: String, symbol: String, on: Bool, color: NSColor, help: String, set: (Tile) -> Void)
        let all: [T] = [
            ("Trackpad", "rectangle.and.hand.point.up.left.fill", trackpadOn, .controlAccentColor, "Hold ⌥ and slide along an edge of the trackpad",
             { trackpadOn = $0.isOn; Pref.set($0.isOn, "trackpadOn") }),
            ("Snapping", "rectangle.split.2x1.fill", WindowSnap.enabled, .controlAccentColor, "Move windows with shortcuts", { WindowSnap.enabled = $0.isOn }),
            ("Clipboard", "doc.on.clipboard.fill", Clipboard.shared.enabled, .controlAccentColor, "Remember what you copy", { Clipboard.shared.setEnabled($0.isOn) }),
            // The microphone itself, not its shortcut (that's in Settings): red while muted.
            ("Mute Mic", "mic.slash.fill", MicMute.isMuted(), .systemRed, "Mute every microphone for every app", { t in
                if !MicMute.setMuted(t.isOn) { HUD.show("This mic can't be muted", red: true) }
                t.isOn = MicMute.isMuted()
                self.refreshIcon()
            }),
            ("Drag to Switch", "hand.draw.fill", DragRaise.enabled, .controlAccentColor, "Rest a dragged file on a window to bring it forward. The Dock restarts once",
             { DragRaise.enabled = $0.isOn }),
            ("Smooth Scroll", "computermouse.fill", GameScroll.smooth, .controlAccentColor, "Smooth scrolling with a mouse wheel", { GameScroll.smooth = $0.isOn }),
        ]
        let tiles = all.enumerated().map { i, t in
            let tile = Tile(NSRect(x: 12 + CGFloat(i % 3) * (w + gap), y: 6 + CGFloat(1 - i / 3) * (h + gap), width: w, height: h),
                            t.name, t.symbol, on: t.on, color: t.color, help: t.help)
            tile.onClick = { [unowned tile] in
                tile.isOn.toggle(); t.set(tile); SettingsModel.shared.objectWillChange.send()
            }
            return tile
        }
        menu.addItem(Self.row(height: 2 * h + gap + 12, tiles))
    }

    // Where to put the window you were using. Pointing at one shows its name and shortcut.
    static let positions = ["left", "right", "top", "bottom", "fill", "center", "restore",
                            "topLeft", "topRight", "bottomLeft", "bottomRight", "firstThird", "centerThird", "lastThird"]
    static let parts: [String: Snap] = [
        "left": .left, "right": .right, "top": .top, "bottom": .bottom, "topLeft": .topLeft, "topRight": .topRight,
        "bottomLeft": .bottomLeft, "bottomRight": .bottomRight, "firstThird": .firstThird, "centerThird": .centerThird, "lastThird": .lastThird, "fill": .full,
    ]
    private func addPositions(_ menu: NSMenu) {
        let heading = HeadingRow("Move Window", width: Self.rowWidth)
        let rest = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
        heading.detail = rest
        let headingItem = NSMenuItem()
        headingItem.view = heading
        menu.addItem(headingItem)

        let gap: CGFloat = 6, w = (Self.rowWidth - 24 - 6 * gap) / 7, h: CGFloat = 28
        let buttons = Self.positions.enumerated().compactMap { i, id -> PositionButton? in
            guard let c = Commands.all.first(where: { $0.id == id }) else { return nil }
            let unit = CGRect(x: 0, y: 0, width: 300, height: 300)  // rounded to whole points, then scaled to 1 x 1
            let part = id == "center" ? CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6) : Self.parts[id].map { snapRect($0, in: unit) }
                .map { CGRect(x: $0.minX / 300, y: $0.minY / 300, width: $0.width / 300, height: $0.height / 300) }
            let b = PositionButton(NSRect(x: 12 + CGFloat(i % 7) * (w + gap), y: 6 + CGFloat(1 - i / 7) * (h + gap), width: w, height: h),
                                   label: c.title, part: part, symbol: "arrow.uturn.backward")
            let keys = WindowSnap.enabled ? Commands.shared.shortcut(c)?.label ?? "" : ""
            b.onHover = { [weak heading] on in heading?.detail = on ? c.title.replacingOccurrences(of: " (again to undo)", with: "") + "  " + keys : rest }
            b.onClick = { [weak menu] in Self.closing(menu, c.run) }
            return b
        }
        menu.addItem(Self.row(height: 2 * h + gap + 10, buttons))
        add(menu, "Fit All Windows", "rectangle.grid.2x2", checked: tiled) { toggleTiling() }
        let sub = submenu(menu, "Layouts", "rectangle.3.group")
        for l in Layouts.shared.all {
            let c = Layouts.command(l), item = add(sub, l.name) { Layouts.shared.use(l.id) }
            if WindowSnap.enabled, let slot = l.slot, Commands.shared.shortcut(c) == c.preset {
                item.keyEquivalent = String(slot); item.keyEquivalentModifierMask = [.control, .option]
            }
        }
        if !Layouts.shared.all.isEmpty { sub.addItem(.separator()) }
        add(sub, "Save Windows as a Layout…") { Layouts.shared.saveAs() }
        if !Layouts.shared.all.isEmpty { add(sub, "Edit Layouts…") { SettingsWindow.show(.windows) } }
    }

    // Size and speed, with a live picture of the trackpad. What each edge does is in Settings.
    private func addTrackpad(_ menu: NSMenu) {
        let sub = submenu(menu, "Trackpad Size and Speed", "rectangle.and.hand.point.up.left")
        let preview = TrackpadPreview(frame: NSRect(x: 0, y: 0, width: Self.rowWidth, height: 122))
        preview.inset = 14
        let previewItem = NSMenuItem()
        previewItem.view = preview
        sub.addItem(previewItem)
        sub.addItem(sliderRow("Size", value: Double((edgeWidth - 0.10) / 0.20), icons: ("rectangle.split.3x1", "rectangle.split.3x1.fill")) { t, done in
            edgeWidth = 0.10 + Float(t) * 0.20; bottomHeight = edgeWidth + 0.04
            preview.needsDisplay = true
            if done { Pref.set(edgeWidth, "zoneSize"); SettingsModel.shared.objectWillChange.send() }
        })
        sub.addItem(sliderRow("Speed", value: Double((0.08 - stepDistance) / 0.055), icons: ("tortoise", "hare")) { t, done in
            stepDistance = 0.08 - Float(t) * 0.055
            if done { Pref.set(stepDistance, "slideStep"); SettingsModel.shared.objectWillChange.send() }
        })
        sub.addItem(.separator())
        add(sub, "What Each Edge Does…") { SettingsWindow.show(.trackpad) }
    }

    private func addStayAwake(_ menu: NSMenu) {
        let on = StayAwake.isOn
        // "Stay Awake · until 14:30" for a timer, "Stay Awake · until off" without one.
        func title(_ until: Date?) -> String {
            guard let until else { return "Stay Awake" }
            return until.timeIntervalSinceNow > 365 * 24 * 3600 ? "Stay Awake · until off"
                : "Stay Awake · until " + DateFormatter.localizedString(from: until, dateStyle: .none, timeStyle: .short)
        }
        // The switch alone keeps the Mac awake until it's turned off; picking a time below sets a timer instead.
        let timers = ButtonRow(frame: NSRect(x: 0, y: 0, width: Self.rowWidth, height: Self.rowHeight))
        var label: NSTextField?
        // The menu stays open while these are used, so the title follows straight away.
        func show(_ until: Date?) { label?.stringValue = title(until) }
        let row = toggle(title(on ? StayAwake.until : nil), on: on) { wantOn, sw in
            timers.selected = nil
            if wantOn {
                AutoAwake.shared.userChoseTimer()
                show(StayAwake.endDate(minutes: StayAwake.untilTurnedOff))
                StayAwake.turnOn(minutes: StayAwake.untilTurnedOff) { ok in if !ok { sw.isOn = false; show(nil) } }
            } else {
                StayAwake.turnOff()
                AutoAwake.shared.userTurnedOffStayAwake()
                show(nil)
            }
        }
        label = row.item.view?.subviews.compactMap { $0 as? NSTextField }.first
        menu.addItem(row.item)
        // Picking a time turns it on for that long (or restarts the timer from now if it's already on).
        // Only a running timer is highlighted.
        timers.names = StayAwake.durations.map(\.short)
        timers.selected = on && StayAwake.until != nil && !StayAwake.isEndless
            ? StayAwake.durations.firstIndex { $0.minutes == StayAwake.chosenMinutes } : nil
        let timersItem = NSMenuItem()
        timersItem.view = timers
        menu.addItem(timersItem)
        timers.onPick = { i in
            let minutes = StayAwake.durations[i].minutes
            StayAwake.chosenMinutes = minutes
            AutoAwake.shared.userChoseTimer()
            row.switch.isOn = true
            show(StayAwake.endDate(minutes: minutes))
            StayAwake.turnOn(minutes: minutes) { ok in if !ok { row.switch.isOn = false; timers.selected = nil; show(nil) } }
        }
    }

    // A volume slider for every app with sound, straight in the menu; which output each uses is in a submenu.
    private func addAppVolume(_ menu: NSMenu) {
        guard #available(macOS 14.2, *) else { return }
        let audio = AppAudio.shared
        audio.onSystemVolumeChange = nil
        guard audio.enabled else { return }  // switched on and off in Settings
        let apps = audio.apps()
        guard !apps.isEmpty else { return }
        menu.addItem(.separator())
        let heading = NSMenuItem()
        heading.view = HeadingRow("App Volume", width: Self.rowWidth)
        menu.addItem(heading)
        let onlyOnePlaying = apps.filter(\.playing).count == 1
        for app in apps {
            if onlyOnePlaying && app.playing {
                // the only app making sound: its slider is the Mac's own volume slider
                let (item, slider) = volumeRow(app, Double(audio.systemVolume)) { v, _ in audio.setSystemVolume(Float(v)) }
                // follow the volume keys, Control Center and the trackpad while the menu is open
                audio.onSystemVolumeChange = { [weak slider] v in
                    if let slider, !slider.dragging { slider.value = Double(v) }
                }
                menu.addItem(item)
            } else {
                menu.addItem(volumeRow(app, Double(audio.volume(app.key))) { v, done in
                    if done { audio.setVolume(Float(v), for: app.key) } else { audio.previewVolume(Float(v), for: app.key) }
                }.0)
            }
        }
        let devices = audio.outputDevices()
        guard devices.count > 1 || apps.contains(where: { audio.device($0.key) != nil }) else { return }
        let outputs = submenu(menu, "Sound Output for Each App", "hifispeaker")
        for app in apps {
            let sub = submenu(outputs, app.name)
            outputs.items.last?.image = Self.small(app.icon)
            let current = audio.device(app.key)
            add(sub, "System Default", checked: current == nil) { audio.setDevice(nil, for: app.key) }
            for d in devices { add(sub, d.name, checked: current == d.uid) { audio.setDevice(d.uid, for: app.key) } }
        }
    }

    private static func small(_ icon: NSImage?) -> NSImage? {
        let i = icon?.copy() as? NSImage
        i?.size = NSSize(width: 16, height: 16)
        return i
    }

    // [icon] Name ━━━━●━━━━ 80%
    func volumeRow(_ app: AudioApp, _ value: Double, _ changed: @escaping (Double, Bool) -> Void) -> (NSMenuItem, DrawnSlider) {
        let (w, h) = (Self.rowWidth, Self.rowHeight)
        let icon = NSImageView(frame: NSRect(x: 14, y: (h - 18) / 2, width: 18, height: 18))
        icon.image = app.icon ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil)
        let name = NSTextField(labelWithString: app.name)
        name.font = .menuFont(ofSize: 0); name.lineBreakMode = .byTruncatingTail
        name.sizeToFit()
        name.frame = NSRect(x: 38, y: ((h - name.frame.height) / 2).rounded(), width: 92, height: name.frame.height)
        let percent = NSTextField(labelWithString: "")
        percent.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular); percent.textColor = .secondaryLabelColor; percent.alignment = .right
        percent.frame = NSRect(x: w - 14 - 38, y: (h - 14) / 2, width: 38, height: 14)
        let slider = DrawnSlider(frame: NSRect(x: 134, y: (h - 20) / 2, width: w - 14 - 38 - 4 - 134, height: 20))
        slider.onValue = { [weak percent] v in percent?.stringValue = "\(Int((v * 100).rounded()))%" }
        slider.value = min(max(value, 0), 1)
        slider.onChange = changed
        slider.setAccessibilityLabel("Volume of \(app.name)")
        return (Self.row(height: h, [icon, name, slider, percent]), slider)
    }

    // The latest copies: choosing one pastes it, like in the history window.
    private func addClipboard(_ menu: NSMenu) {
        let clip = Clipboard.shared
        guard clip.enabled else { return }
        let sub = submenu(menu, "Clipboard", "doc.on.clipboard")
        let recent = Clipboard.matches("", clip.items).prefix(8)
        for item in recent {
            let mi = add(sub, item.text.map(Clipboard.preview) ?? item.file?.lastPathComponent ?? "Image", item.pinned ? "pin.fill" : nil) { ClipboardWindow.pick(item) }
            if item.isImage, let t = item.thumb?.copy() as? NSImage, t.size.height > 0 {
                let k = min(1, 40 / t.size.width, 24 / t.size.height)
                t.size = NSSize(width: t.size.width * k, height: t.size.height * k)
                mi.image = t
            }
        }
        if recent.isEmpty { add(sub, "Nothing copied yet") }
        sub.addItem(.separator())
        let keys = Self.keys("clipboard")
        add(sub, "Show All and Search…" + (keys.isEmpty ? "" : "   \(keys)")) { ClipboardWindow.show() }
        add(sub, "Remove Formatting From the Clipboard") { clip.makePlain() }
        if clip.items.contains(where: { !$0.pinned }) { add(sub, "Clear") { clip.clear() } }
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ symbol: String? = nil, checked: Bool = false, _ run: (() -> Void)? = nil) -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        if let run {
            let a = Action { _ in run() }
            actions.append(a)
            mi.target = a
            mi.action = #selector(Action.fire(_:))
        }
        mi.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        mi.state = checked ? .on : .off
        mi.isEnabled = run != nil
        menu.addItem(mi)
        return mi
    }

    private func submenu(_ menu: NSMenu, _ title: String, _ symbol: String? = nil) -> NSMenu {
        let mi = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        mi.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
        let sub = NSMenu()
        sub.autoenablesItems = false
        mi.submenu = sub
        menu.addItem(mi)
        return sub
    }

    static let rowWidth: CGFloat = 320, rowHeight: CGFloat = 32, inset: CGFloat = 14

    // A row with the title on the left and an on/off switch on the right. The menu stays open when it's flipped.
    private func toggle(_ title: String, on: Bool,
                        _ changed: @escaping (Bool, ToggleSwitch) -> Void) -> (item: NSMenuItem, switch: ToggleSwitch) {
        let (w, h, inset) = (Self.rowWidth, Self.rowHeight, Self.inset)
        let view = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        let sw = ToggleSwitch(frame: NSRect(x: w - 14 - 40, y: (h - 24) / 2, width: 40, height: 24))
        sw.isOn = on
        sw.setAccessibilityLabel(title)
        sw.onChange = { [unowned sw] in changed($0, sw) }
        let label = NSTextField(labelWithString: title)
        label.font = .menuFont(ofSize: 0)
        label.sizeToFit()
        label.frame = NSRect(x: inset, y: ((h - label.frame.height) / 2).rounded(),
                             width: sw.frame.minX - inset - 8, height: label.frame.height)
        label.lineBreakMode = .byTruncatingTail
        view.addSubview(label)
        view.addSubview(sw)
        let mi = NSMenuItem()
        mi.view = view
        return (mi, sw)
    }

    // [Title] [icon] ━━━━●━━━━ [icon]. `changed` gets the value while dragging and once more with done = true.
    private func sliderRow(_ title: String?, value: Double, icons: (String, String),
                           _ changed: @escaping (Double, Bool) -> Void) -> NSMenuItem {
        let (w, h, inset) = (Self.rowWidth, Self.rowHeight, Self.inset)
        let view = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        var x = inset
        if let title {
            let label = NSTextField(labelWithString: title)
            label.font = .menuFont(ofSize: 0)
            label.sizeToFit()
            label.frame.origin = NSPoint(x: x, y: ((h - label.frame.height) / 2).rounded())
            view.addSubview(label)
            x += 52
        }
        func icon(_ name: String, _ at: CGFloat) {
            let iv = NSImageView(frame: NSRect(x: at, y: (h - 18) / 2, width: 18, height: 18))
            iv.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
            iv.contentTintColor = .secondaryLabelColor
            iv.imageScaling = .scaleProportionallyDown
            view.addSubview(iv)
        }
        icon(icons.0, x)
        icon(icons.1, w - 14 - 18)
        let slider = DrawnSlider(frame: NSRect(x: x + 24, y: (h - 20) / 2, width: w - 14 - 24 - (x + 24), height: 20))
        slider.value = min(max(value, 0), 1)
        slider.onChange = changed
        if let title { slider.setAccessibilityLabel(title) }
        view.addSubview(slider)
        let mi = NSMenuItem()
        mi.view = view
        return mi
    }
}

// An on/off switch drawn by hand: the system one looks greyed out inside menus.
final class ToggleSwitch: NSView {
    var isOn = false { didSet { needsDisplay = true; setAccessibilityValue(isOn) } }
    var onChange: ((Bool) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.checkBox)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let track = NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        (isOn ? NSColor.controlAccentColor : NSColor.secondaryLabelColor.withAlphaComponent(0.35)).setFill()
        track.fill()
        let d = bounds.height - 4
        let knob = NSRect(x: isOn ? bounds.maxX - d - 2 : 2, y: 2, width: d, height: d)
        NSColor.white.setFill()
        NSBezierPath(ovalIn: knob).fill()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseUp(with event: NSEvent) { flip() }
    override func accessibilityPerformPress() -> Bool { flip(); return true }
    private func flip() { isOn.toggle(); onChange?(isOn) }
}

// Equal-width buttons side by side; the selected one is filled.
final class ButtonRow: NSView {
    var names: [String] = []
    var selected: Int? { didSet { needsDisplay = true } }
    var onPick: ((Int) -> Void)?
    private let gap: CGFloat = 6

    private func rect(_ i: Int) -> NSRect {
        let left = MenuBar.inset, right = bounds.width - 14
        let w = (right - left - gap * CGFloat(names.count - 1)) / CGFloat(names.count)
        return NSRect(x: left + CGFloat(i) * (w + gap), y: 4, width: w, height: bounds.height - 8)
    }

    override func draw(_ dirtyRect: NSRect) {
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        for (i, name) in names.enumerated() {
            let r = rect(i), on = i == selected
            (on ? NSColor.controlAccentColor : NSColor.secondaryLabelColor.withAlphaComponent(0.2)).setFill()
            NSBezierPath(roundedRect: r, xRadius: 7, yRadius: 7).fill()
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: on ? NSColor.white : NSColor.labelColor]
            let size = name.size(withAttributes: attrs)
            name.draw(at: NSPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2), withAttributes: attrs)
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseUp(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let i = names.indices.first(where: { rect($0).contains(p) }) else { return }
        selected = i
        onPick?(i)
    }
}

// A slider drawn by hand, for the same reason as the switch.
final class DrawnSlider: NSView {
    var value = 0.5 { didSet { needsDisplay = true; setAccessibilityValue(Int((value * 100).rounded())); onValue?(value) } }
    var onValue: ((Double) -> Void)?  // every change, also from outside
    var onChange: ((Double, Bool) -> Void)?
    private(set) var dragging = false
    private let knob: CGFloat = 18

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        let left = knob / 2, right = bounds.width - knob / 2, mid = bounds.midY
        let x = left + (right - left) * value
        NSColor.secondaryLabelColor.withAlphaComponent(0.25).setFill()
        NSBezierPath(roundedRect: NSRect(x: left, y: mid - 2, width: right - left, height: 4), xRadius: 2, yRadius: 2).fill()
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: NSRect(x: left, y: mid - 2, width: x - left, height: 4), xRadius: 2, yRadius: 2).fill()
        let k = NSBezierPath(ovalIn: NSRect(x: x - knob / 2, y: mid - knob / 2, width: knob, height: knob).insetBy(dx: 0.5, dy: 0.5))
        NSColor.white.setFill()
        k.fill()
        NSColor.black.withAlphaComponent(0.2).setStroke()
        k.stroke()
    }

    private func track(_ event: NSEvent, done: Bool) {
        let p = convert(event.locationInWindow, from: nil)
        value = min(max((p.x - knob / 2) / (bounds.width - knob), 0), 1)
        onChange?(value, done)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { dragging = true; track(event, done: false) }
    override func mouseDragged(with event: NSEvent) { track(event, done: false) }
    override func mouseUp(with event: NSEvent) { dragging = false; track(event, done: true) }
    override func accessibilityPerformIncrement() -> Bool { value = min(value + 0.1, 1); onChange?(value, true); return true }
    override func accessibilityPerformDecrement() -> Bool { value = max(value - 0.1, 0); onChange?(value, true); return true }
}

// A small trackpad with its zones drawn to scale, each with the colour and symbol of what it does.
final class TrackpadPreview: NSView {
    var inset = MenuBar.inset  // 14 centres it
    override func draw(_ dirtyRect: NSRect) {
        let ph = bounds.height - 16, pw = (ph * 1.6).rounded()
        let pad = NSRect(x: (inset + (bounds.width - 14 - inset - pw) / 2).rounded(), y: 8, width: pw, height: ph)
        let shape = NSBezierPath(roundedRect: pad, xRadius: 10, yRadius: 10)
        NSColor.secondaryLabelColor.withAlphaComponent(0.12).setFill()
        shape.fill()
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()

        let ew = pad.width * CGFloat(edgeWidth), bh = pad.height * CGFloat(bottomHeight)
        let left = NSRect(x: pad.minX, y: pad.minY, width: ew, height: pad.height)
        let right = NSRect(x: pad.maxX - ew, y: pad.minY, width: ew, height: pad.height)
        let bottom = NSRect(x: pad.minX + ew, y: pad.minY, width: pad.width - 2 * ew, height: bh)
        let top = NSRect(x: pad.minX + ew, y: pad.maxY - bh, width: pad.width - 2 * ew, height: bh)
        for (r, action, up) in [(left, edges.left, 0.0), (right, edges.right, 0), (bottom, edges.bottom, 3), (top, edges.top, -3)] {
            action.color.withAlphaComponent(action == .off ? 0.15 : 0.6).setFill()
            r.insetBy(dx: 1, dy: 1).fill()
            if let symbol = action.symbol { icon(symbol, in: r.offsetBy(dx: 0, dy: up)) }
        }
        NSGraphicsContext.restoreGraphicsState()
        NSColor.secondaryLabelColor.withAlphaComponent(0.35).setStroke()
        shape.stroke()
    }

    private func icon(_ name: String, in r: NSRect) {
        guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold)) else { return }
        let s = img.size
        let at = NSRect(x: r.midX - s.width / 2, y: r.midY - s.height / 2, width: s.width, height: s.height)
        let tinted = NSImage(size: s, flipped: false) { b in
            img.draw(in: b)
            NSColor.labelColor.set()
            b.fill(using: .sourceAtop)
            return true
        }
        tinted.draw(in: at)
    }
}
