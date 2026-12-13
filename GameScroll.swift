import AppKit

// Mouse-wheel fixes. Both only touch real mouse wheels: trackpad and Magic Mouse gestures are left alone.
//
// Reverse mouse scrolling: macOS has one scroll direction for the trackpad and the mouse, so "natural" scrolling
// on the trackpad makes a mouse wheel scroll backwards. This flips just the wheel.
//
// Shift-scroll fix for games. macOS turns Shift + mouse wheel into a sideways scroll, so in games where Shift is
// sneak/sprint the hotbar scrolls the wrong way (or not at all) while Shift is held. While a game is in front,
// this takes Shift off mouse-wheel events and turns them back into normal up/down scrolls. The game still sees
// Shift held through the keyboard. Trackpad scrolling and every other app are left alone.
enum GameScroll {
    static var enabled = Pref.bool("gameShiftFix", default: true) { didSet { Pref.set(enabled, "gameShiftFix"); update() } }
    static var reverseMouse = Pref.bool("reverseMouse", default: false) { didSet { Pref.set(reverseMouse, "reverseMouse"); update() } }
    private static var gameInFront = false { didSet { if gameInFront != oldValue { update() } } }
    private static var tap: CFMachPort?

    // Scrolling only passes through this app while one of the fixes needs it.
    private static var needed: Bool { reverseMouse || (enabled && gameInFront) }
    private static func update() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: needed) }
    }

    static func start() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            gameInFront = isGame(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
        gameInFront = isGame(NSWorkspace.shared.frontmostApplication)

        // Changing events (not just watching them) needs an active tap; it only sees scroll-wheel events.
        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: { _, type, event, _ in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                // Only turn it back on here: turning it off from inside would notify this callback again.
                if GameScroll.needed, let tap = GameScroll.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            } else {
                if GameScroll.enabled && GameScroll.gameInFront { fixShiftScroll(event) }
                if GameScroll.reverseMouse { reverseWheel(event) }
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: nil) else { print("game scroll fix: could not watch the mouse wheel"); return }
        tap = t
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
        update()
    }

    // Games declare a games category in their Info.plist (that's also what turns on macOS Game Mode).
    // Many don't, so also: Minecraft Java Edition (a plain "java" process) by name, and anything installed by Steam.
    static func isGame(_ app: NSRunningApplication?) -> Bool {
        guard let app else { return false }
        if let url = app.bundleURL, let category = Bundle(url: url)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String,
           category.hasPrefix("public.app-category.") && category.hasSuffix("games") { return true }
        let name = (app.localizedName ?? "").lowercased()
        let path = (app.executableURL?.path ?? "").lowercased()
        return path.contains("/steamapps/") || name.contains("minecraft") || name == "java" || path.contains("minecraft") || path.hasSuffix("/java")
    }
}

// A real mouse wheel: trackpad and Magic Mouse scrolls always come with a gesture or momentum phase.
func isMouseWheel(_ event: CGEvent) -> Bool {
    event.getIntegerValueField(.scrollWheelEventScrollPhase) == 0 && event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0
}

// Flips a mouse-wheel scroll (both directions, so sideways wheels and Shift-scrolling flip too).
func reverseWheel(_ event: CGEvent) {
    guard isMouseWheel(event) else { return }
    for (line, fixed, point) in [(CGEventField.scrollWheelEventDeltaAxis1, CGEventField.scrollWheelEventFixedPtDeltaAxis1, CGEventField.scrollWheelEventPointDeltaAxis1),
                                 (.scrollWheelEventDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2, .scrollWheelEventPointDeltaAxis2)] {
        // Read all three first: setting the line delta also rewrites the other two, so flipping them one by one
        // would flip those back.
        let l = event.getIntegerValueField(line), f = event.getDoubleValueField(fixed), p = event.getIntegerValueField(point)
        event.setIntegerValueField(line, value: -l)
        event.setDoubleValueField(fixed, value: -f)
        event.setIntegerValueField(point, value: -p)
    }
}

// Takes Shift off a mouse-wheel event and moves a sideways scroll back to up/down. Trackpad and Magic Mouse
// gestures (which have a scroll phase) aren't touched.
func fixShiftScroll(_ event: CGEvent) {
    guard event.flags.contains(.maskShift), isMouseWheel(event) else { return }
    event.flags.remove(.maskShift)
    guard event.getIntegerValueField(.scrollWheelEventDeltaAxis1) == 0,
          event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1) == 0 else { return }
    event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: event.getIntegerValueField(.scrollWheelEventDeltaAxis2))
    event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2))
    event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2))
    event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: 0)
    event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: 0)
    event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: 0)
}
