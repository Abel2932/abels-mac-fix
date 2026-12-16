import AppKit

// One-handed tiling (off by default, switched in the menu): hold the RIGHT Option key, which sits next to the
// arrow keys on a MacBook, and press an arrow with the same hand.
//   Right Option + ← / →   left / right half      Right Option + ↑   fill the screen / back
//   Right Option + ↓        swap the two windows of a split screen
// The Control + Option shortcuts keep working. Side effect: while this is on, Right Option + arrow no longer
// moves the text cursor by a word; the left Option key still does.
//
// Unlike the rest of the app's keyboard watching, this has to stop those arrow presses from also reaching the
// app you're typing in, so it uses its own event tap that can drop events. It only looks at arrow-key presses,
// drops only the four combinations above, and is only created while the switch is on.
enum OneHandTiling {
    static var enabled = Pref.bool("oneHandTiling", default: false) { didSet { Pref.set(enabled, "oneHandTiling"); apply() } }
    private static var tap: CFMachPort?
    private static var source: CFRunLoopSource?
    private static var swallowed = Set<Int64>()  // arrows whose press was dropped, so their release is dropped too

    // Device-dependent modifier bits (IOKit's NX_DEVICELALTKEYMASK / NX_DEVICERALTKEYMASK): which Option key is down.
    private static let leftOption: UInt64 = 0x20, rightOption: UInt64 = 0x40
    private static let arrows: [Int64: () -> Void] = [
        123: { WindowSnap.perform(.left) }, 124: { WindowSnap.perform(.right) },
        126: { WindowSnap.toggleFill() }, 125: { WindowSnap.swapHalves() },
    ]

    static func apply() {
        if enabled, tap == nil { start() }
        if !enabled, let t = tap {
            CGEvent.tapEnable(tap: t, enable: false)
            if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
            CFMachPortInvalidate(t)
            tap = nil; source = nil
        }
    }

    private static func start() {
        guard AXIsProcessTrusted() else { return }  // started again from startTrackpadAndKeys once it's allowed
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.keyUp.rawValue)
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: callback, userInfo: nil) else { return }
        tap = t
        source = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
    }

    // Right Option alone (no Command, Control, Shift, and not the left Option) plus an arrow key.
    static func isOurs(keycode: Int64, flags: CGEventFlags) -> Bool {
        let raw = flags.rawValue
        return arrows[keycode] != nil && raw & rightOption != 0 && raw & leftOption == 0
            && flags.intersection([.maskCommand, .maskControl, .maskShift]).isEmpty
    }

    private static let callback: CGEventTapCallBack = { _, type, event, _ in
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        // A release is dropped only if its press was, whatever keys are held by then, so no app is left
        // thinking an arrow is still down (or sees a release without its press).
        if type == .keyUp { return swallowed.remove(code) != nil ? nil : Unmanaged.passUnretained(event) }
        guard isOurs(keycode: code, flags: event.flags) else { return Unmanaged.passUnretained(event) }
        // Act once per press (not on key repeat).
        if event.getIntegerValueField(.keyboardEventAutorepeat) == 0, let run = arrows[code] {
            swallowed.insert(code)
            DispatchQueue.main.async(execute: run)
        } else if !swallowed.contains(code) {
            return Unmanaged.passUnretained(event)  // a repeat of an arrow that was already held before Right Option
        }
        return nil
    }

    // The app's logo: the menu-bar trackpad glyph in white on an orange tile.
    static func logo(_ size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
            let tile = NSBezierPath(roundedRect: r.insetBy(dx: size * 0.04, dy: size * 0.04), xRadius: size * 0.23, yRadius: size * 0.23)
            NSGradient(starting: NSColor(red: 1, green: 0.70, blue: 0.36, alpha: 1), ending: NSColor(red: 1, green: 0.42, blue: 0, alpha: 1))?
                .draw(in: tile, angle: -45)
            let k = size * 0.68 / 20, ox = (size - 20 * k) / 2, oy = (size - 15 * k) / 2
            let at = { (x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) in NSRect(x: ox + x * k, y: oy + y * k, width: w * k, height: h * k) }
            NSColor.white.set()
            let pad = NSBezierPath(roundedRect: at(1.75, 1.75, 16.5, 11.5), xRadius: 3 * k, yRadius: 3 * k)
            pad.lineWidth = 1.5 * k; pad.stroke()
            for z in [at(3.5, 3.5, 2, 8), at(14.5, 3.5, 2, 8), at(6.5, 3.5, 7, 2)] { NSBezierPath(roundedRect: z, xRadius: k, yRadius: k).fill() }
            return true
        }
    }

    // Shown when the switch is turned on; returns false if the person cancels.
    static func confirmTurnOn() -> Bool {
        let alert = NSAlert()
        alert.icon = logo(64)
        alert.messageText = "Turn on One-Handed Tiling?"
        alert.informativeText = "Right Option + arrows tiles windows; ↓ swaps the two halves.\nRight Option stops jumping between words; left Option still does."
        alert.addButton(withTitle: "Turn On")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }
}
