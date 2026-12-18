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
    }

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

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        actions.removeAll()

        if !AXIsProcessTrusted() { add(menu, "Allow Accessibility…") { openPrivacySettings("Privacy_Accessibility") } }
        if !CGPreflightListenEventAccess() { add(menu, "Allow Input Monitoring…") { openPrivacySettings("Privacy_ListenEvent") } }
        if !menu.items.isEmpty { menu.addItem(.separator()) }

        // Size and speed sliders. While one is dragged, a live picture of the trackpad zones appears under them
        // (under, so the menu grows downward and the slider doesn't move away from the pointer).
        let preview = TrackpadPreview(frame: NSRect(x: 0, y: 0, width: Self.rowWidth, height: 122))
        let previewItem = NSMenuItem()
        previewItem.view = preview
        previewItem.isHidden = true
        let showPreview = { (dragging: Bool) in if previewItem.isHidden == dragging { previewItem.isHidden = !dragging } }
        let sizeRow = sliderRow("Size", value: Double((edgeWidth - 0.10) / 0.20),
                                icons: ("rectangle.split.3x1", "rectangle.split.3x1.fill")) { t, done in
            edgeWidth = 0.10 + Float(t) * 0.20; bottomHeight = edgeWidth + 0.04
            preview.needsDisplay = true
            showPreview(!done)
            if done { Pref.set(edgeWidth, "zoneSize") }
        }
        let speedRow = sliderRow("Speed", value: Double((0.08 - stepDistance) / 0.055), icons: ("tortoise", "hare")) { t, done in
            stepDistance = 0.08 - Float(t) * 0.055
            preview.needsDisplay = true
            showPreview(!done)
            if done { Pref.set(stepDistance, "slideStep") }
        }
        let dim = { (on: Bool) in for row in [previewItem, sizeRow, speedRow] { row.view?.alphaValue = on ? 1 : 0.4 } }
        dim(trackpadOn)
        menu.addItem(toggle("Trackpad Sliders", on: trackpadOn) { on, _ in
            trackpadOn = on; Pref.set(on, "trackpadOn"); dim(on)
        }.item)
        menu.addItem(sizeRow)
        menu.addItem(speedRow)
        menu.addItem(previewItem)
        menu.addItem(.separator())
        menu.addItem(toggle("Window Snapping", on: WindowSnap.enabled) { on, _ in
            WindowSnap.enabled = on; SettingsModel.shared.snapOn = on
        }.item)
        // Resting on another window or Dock icon while dragging a file brings that app forward (like Windows).
        let dragDelay = sliderRow("Delay", value: DragRaise.sliderValue, icons: ("tortoise", "hare")) { t, done in
            DragRaise.setSlider(t)
        }
        dragDelay.view?.alphaValue = DragRaise.enabled ? 1 : 0.4
        menu.addItem(toggle("Drag to Switch Apps", on: DragRaise.enabled) { on, _ in
            DragRaise.enabled = on; dragDelay.view?.alphaValue = on ? 1 : 0.4
        }.item)
        menu.addItem(dragDelay)

        addAppVolume(menu)
        // Right Option + M mutes every microphone on the Mac, for every app.
        menu.addItem(toggle("Mic Mute (Right ⌥ M)", on: MicMute.enabled) { on, _ in MicMute.enabled = on }.item)
        menu.addItem(.separator())
        addClipboard(menu)
        menu.addItem(.separator())
        addStayAwake(menu)
        menu.addItem(.separator())
        if AgentGlow.shared.state != .off {
            add(menu, "Hide Screen Glow") { AgentGlow.shared.dismiss() }
        }
        if let version = Updater.shared.available {
            add(menu, "Update to \(version)…") { Updater.shared.install() }
        }
        let settings = add(menu, "Settings…") { SettingsWindow.show() }
        settings.keyEquivalent = ","
        #if DEV
        Dev.addMenuItems({ title, run in _ = self.add(menu, title, run) }, slider: { title, value, icons, changed in
            menu.addItem(self.sliderRow(title, value: value, icons: icons, changed))
        })
        #endif
        add(menu, "Quit Abel's Mac Fix") { NSApp.terminate(nil) }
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

    private func addAppVolume(_ menu: NSMenu) {
        guard #available(macOS 14.2, *) else { return }
        let audio = AppAudio.shared
        menu.addItem(.separator())
        audio.onSystemVolumeChange = nil
        // The apps are listed under the switch and appear or disappear as it's flipped.
        var appItems: [NSMenuItem] = []
        menu.addItem(toggle("App Volume", on: audio.enabled) { on, _ in
            audio.enabled = on
            appItems.forEach { $0.isHidden = !on }
        }.item)
        let apps = audio.apps()
        let devices = audio.outputDevices()
        let onlyOnePlaying = apps.filter(\.playing).count == 1
        for app in apps {
            let sub = submenu(menu, app.name)
            appItems.append(menu.items.last!)
            menu.items.last?.isHidden = !audio.enabled
            if let icon = app.icon?.copy() as? NSImage {
                icon.size = NSSize(width: 16, height: 16)
                menu.items.last?.image = icon
            }
            if onlyOnePlaying && app.playing {
                // the only app making sound: its slider is the Mac's own volume slider
                let row = sliderRow(nil, value: Double(audio.systemVolume), icons: ("speaker.fill", "speaker.wave.3.fill")) { v, _ in
                    audio.setSystemVolume(Float(v))
                }
                // follow the volume keys, Control Center and the trackpad while the menu is open
                let slider = row.view?.subviews.compactMap { $0 as? DrawnSlider }.first
                audio.onSystemVolumeChange = { [weak slider] v in
                    if let slider, !slider.dragging { slider.value = Double(v) }
                }
                sub.addItem(row)
            } else {
                sub.addItem(sliderRow(nil, value: Double(audio.volume(app.key)), icons: ("speaker.fill", "speaker.wave.3.fill")) { v, done in
                    if done { audio.setVolume(Float(v), for: app.key) } else { audio.previewVolume(Float(v), for: app.key) }
                })
            }
            sub.addItem(.separator())
            let current = audio.device(app.key)
            add(sub, "System Default", checked: current == nil) { audio.setDevice(nil, for: app.key) }
            for d in devices { add(sub, d.name, checked: current == d.uid) { audio.setDevice(d.uid, for: app.key) } }
        }
    }

    private func addClipboard(_ menu: NSMenu) {
        let clip = Clipboard.shared
        menu.addItem(toggle("Clipboard History", on: clip.enabled) { on, _ in clip.setEnabled(on) }.item)
        let show = add(menu, "Show Clipboard History…") { ClipboardWindow.show() }
        show.keyEquivalent = "c"
        show.keyEquivalentModifierMask = [.command, .option]
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, checked: Bool = false, _ run: (() -> Void)? = nil) -> NSMenuItem {
        let mi = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        if let run {
            let a = Action { _ in run() }
            actions.append(a)
            mi.target = a
            mi.action = #selector(Action.fire(_:))
        }
        mi.state = checked ? .on : .off
        mi.isEnabled = run != nil
        menu.addItem(mi)
        return mi
    }

    private func submenu(_ menu: NSMenu, _ title: String) -> NSMenu {
        let mi = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        sub.autoenablesItems = false
        mi.submenu = sub
        menu.addItem(mi)
        return sub
    }

    static let rowWidth: CGFloat = 300, rowHeight: CGFloat = 34, inset: CGFloat = 26  // inset lines up with menu text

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
    var value = 0.5 { didSet { needsDisplay = true; setAccessibilityValue(Int((value * 100).rounded())) } }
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

// A small trackpad with its zones drawn to scale: brightness left, volume right, keyboard light bottom middle,
// skipping in videos and music top middle.
final class TrackpadPreview: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let ph = bounds.height - 16, pw = (ph * 1.6).rounded()
        let pad = NSRect(x: (MenuBar.inset + (bounds.width - 14 - MenuBar.inset - pw) / 2).rounded(), y: 8, width: pw, height: ph)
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
        // brightness orange, volume blue, keyboard light purple, skipping in videos and music green
        for (z, color) in [(left, NSColor.systemOrange), (right, .systemBlue), (bottom, .systemPurple), (top, .systemGreen)] {
            color.withAlphaComponent(0.6).setFill()
            z.insetBy(dx: 1, dy: 1).fill()
        }

        icon("sun.max.fill", in: left)
        icon("speaker.wave.2.fill", in: right)
        icon("light.max", in: bottom.offsetBy(dx: 0, dy: 3))
        icon("forward.fill", in: top.offsetBy(dx: 0, dy: -3))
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
