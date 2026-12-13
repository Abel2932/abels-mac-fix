import AppKit

// Click the Dock icon of the app you're using to hide its windows, like clicking it in the Windows taskbar.
// Click the icon again and every window comes back. Off by default, since it changes how the Dock behaves.
// It only watches clicks (it never changes or blocks one), and only looks closer at clicks near a screen edge.
enum DockClick {
    static var enabled = Pref.bool("dockClickOn", default: false) { didSet { Pref.set(enabled, "dockClickOn"); update() } }
    private static var tap: CFMachPort?
    private static var pending: (app: NSRunningApplication, at: CGPoint, time: Date)?
    private static let edge: CGFloat = 160  // the Dock can be at most this deep

    private static func update() { if let tap { CGEvent.tapEnable(tap: tap, enable: enabled) } }

    static func start() {
        let mask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue) | CGEventMask(1 << CGEventType.leftMouseUp.rawValue)
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                        eventsOfInterest: mask, callback: { _, type, event, _ in
            switch type {
            case .tapDisabledByTimeout, .tapDisabledByUserInput:
                if DockClick.enabled, let tap = DockClick.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            case .leftMouseDown:
                DockClick.pending = nil
                // The app in front before the Dock reacts to the click.
                let p = event.location
                if DockClick.nearEdge(p), let front = NSWorkspace.shared.frontmostApplication {
                    DispatchQueue.main.async { DockClick.check(front, at: p) }
                }
            case .leftMouseUp:
                DockClick.released(at: event.location)
            default: break
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: nil) else { print("dock click: could not watch the mouse"); return }
        tap = t
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
        update()
    }

    // `p` is in global coordinates with the origin at the top left of the main screen.
    private static func nearEdge(_ p: CGPoint) -> Bool {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let q = NSPoint(x: p.x, y: primaryHeight - p.y)
        guard let f = NSScreen.screens.first(where: { $0.frame.contains(q) })?.frame else { return false }
        return q.y - f.minY < edge || q.x - f.minX < edge || f.maxX - q.x < edge
    }

    // Was this a click on the Dock icon of `front`, which has windows showing?
    private static func check(_ front: NSRunningApplication, at p: CGPoint) {
        guard front.bundleIdentifier != Bundle.main.bundleIdentifier, front.processIdentifier != getpid(),
              let url = front.bundleURL, hasWindows(front.processIdentifier) else { return }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.2)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(p.x), Float(p.y), &hit) == .success, let hit else { return }
        var pid: pid_t = 0
        AXUIElementGetPid(hit, &pid)
        guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.dock",
              axString(hit, kAXSubroleAttribute) == "AXApplicationDockItem",
              let itemURL = axValue(hit, kAXURLAttribute) as? URL,
              itemURL.standardizedFileURL.resolvingSymlinksInPath() == url.standardizedFileURL.resolvingSymlinksInPath() else { return }
        pending = (front, p, Date())
    }

    // Hide only after a plain click: not a drag (rearranging icons) or a long press (the icon's menu).
    private static func released(at p: CGPoint) {
        guard let c = pending else { return }
        pending = nil
        guard hypot(p.x - c.at.x, p.y - c.at.y) < 6, Date().timeIntervalSince(c.time) < 0.8 else { return }
        // The Dock brings the app forward when the button goes up; hide it once that's done.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { c.app.hide() }
    }

    // Normal windows of the app on the current screen(s). Only window owners are read, never their contents.
    private static func hasWindows(_ pid: pid_t) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { ($0[kCGWindowOwnerPID as String] as? Int).map(pid_t.init) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
    }
}
