import AppKit

// While you drag a file, resting over another app's window (or its Dock icon) brings it to the front
// after a short delay, like Windows. Does nothing unless a file drag is in progress.
enum DragRaise {
    // Slider position 0...1: left = slow (0.5 s), right = nearly instant (0.02 s).
    static var sliderValue: Double { (0.5 - delay) / 0.48 }
    static func setSlider(_ t: Double) { delay = 0.5 - min(max(t, 0), 1) * 0.48 }
    static var enabled = Pref.bool("dragRaise", default: false) {
        didSet { Pref.set(enabled, "dragRaise"); apply() }
    }
    static var delay: Double {
        get { UserDefaults.standard.object(forKey: "dragRaiseDelay") as? Double ?? 0.1 }
        set { UserDefaults.standard.set(newValue, forKey: "dragRaiseDelay") }
    }

    private static var monitor: Any?
    private static var timer: Timer?
    private static var baseCount = 0
    private static var last = CGPoint.zero
    private static var lastTime = 0.0
    private static var key: String?
    private static var since = 0.0
    private static var done = false
    private static var draggingApp = false  // an app is being dragged, most likely to add it to the Dock

    static func apply() {
        dockSpring(off: enabled)
        if enabled, monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { e in
                switch e.type {
                case .leftMouseDown: stop(); baseCount = NSPasteboard(name: .drag).changeCount
                case .leftMouseUp: stop()
                default:
                    guard timer == nil else { return }
                    let pb = NSPasteboard(name: .drag)
                    guard pb.changeCount != baseCount else { return }
                    baseCount = pb.changeCount
                    let types = (pb.types ?? []).map(\.rawValue)
                    guard types.contains(where: { $0 == "public.file-url" || $0 == "NSFilenamesPboardType" || $0.contains("promise") }) else { return }
                    begin()
                }
            }
        }
        if !enabled, let m = monitor { NSEvent.removeMonitor(m); monitor = nil; stop() }
    }

    // Resting a file on a Dock icon also makes the Dock spread out that app's windows, on top of the app we just
    // brought up. The Dock has a setting for that: off while this feature is on, and put back when it's turned off.
    // The Dock only reads it when it starts, so it's restarted, but only when the setting really changes.
    private static func dockSpring(off: Bool) {
        let key = "spring-to-expose" as CFString, dock = "com.apple.dock" as CFString
        let mine = Pref.bool("dockSpringOff", default: false)
        if off {
            // Already off and not by us: the person's own choice, so it isn't ours to put back later.
            guard CFPreferencesCopyAppValue(key, dock) as? Bool != false else { return }
            CFPreferencesSetAppValue(key, kCFBooleanFalse, dock)
        } else {
            guard mine else { return }
            CFPreferencesSetAppValue(key, nil, dock)
        }
        guard CFPreferencesAppSynchronize(dock) else { print("drag: couldn't change the Dock setting"); return }
        Pref.set(off, "dockSpringOff")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["Dock"]
        do { try p.run() } catch { print("drag: couldn't restart the Dock") }
        print("drag: Dock window spread \(off ? "off" : "back on")")
    }

    private static func begin() {
        print("drag: file drag started")
        key = nil; done = false; last = cursor(); lastTime = now()
        // Only the file names' extensions are looked at, in memory: an .app means the Dock should get the drop.
        let urls = NSPasteboard(name: .drag).readObjects(forClasses: [NSURL.self],
                                                         options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        draggingApp = urls.contains { $0.pathExtension.lowercased() == "app" }
        let t = Timer(timeInterval: 0.02, repeats: true) { _ in tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    private static func stop() { timer?.invalidate(); timer = nil; key = nil }
    private static func now() -> Double { ProcessInfo.processInfo.systemUptime }
    private static func cursor() -> CGPoint { CGEvent(source: nil)?.location ?? .zero }

    private static func tick() {
        guard CGEventSource.buttonState(.combinedSessionState, button: .left) else { stop(); return }
        let p = cursor(), t = now()
        let speed = Double(hypot(p.x - last.x, p.y - last.y)) / max(t - lastTime, 0.001)
        last = p; lastTime = t
        guard let target = target(at: p) else { key = nil; return }
        if target.key != key { key = target.key; since = t; done = false; return }
        if speed > 300 { since = t; return }
        guard !done, t - since >= delay else { return }
        done = true
        target.raise()
    }

    private struct Target { let key: String; let raise: () -> Void }

    private static func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
    private static func front(_ pid: pid_t) {
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
    }

    private static func target(at p: CGPoint) -> Target? {
        if let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first {
            let app = AXUIElementCreateApplication(dock.processIdentifier)
            AXUIElementSetMessagingTimeout(app, 0.1)
            var hit: AXUIElement?
            if AXUIElementCopyElementAtPosition(app, Float(p.x), Float(p.y), &hit) == .success, let item = hit {
                // Dragging an app onto the Dock adds it there, so leave the Dock alone; nothing behind it either.
                if draggingApp { return nil }
                guard attr(item, kAXSubroleAttribute as String) as? String == "AXApplicationDockItem",
                      let url = attr(item, kAXURLAttribute as String) as? URL else { return nil }
                guard let running = NSWorkspace.shared.runningApplications.first(where: {
                    $0.bundleURL?.standardizedFileURL.path == url.standardizedFileURL.path }), !running.isActive else { return nil }
                let pid = running.processIdentifier
                return Target(key: "dock \(pid)") {
                    print("drag: drag raised dock app \(running.localizedName ?? "?")")
                    running.unhide(); front(pid)
                }
            }
        }
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        var isTop = true
        for w in list where (w[kCGWindowLayer as String] as? Int) == 0 && (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05 {
            guard let d = w[kCGWindowBounds as String] as? NSDictionary, let b = CGRect(dictionaryRepresentation: d),
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, let id = w[kCGWindowNumber as String] as? Int,
                  b.width > 60, b.height > 60 else { continue }
            guard b.contains(p) else { isTop = false; continue }
            if isTop, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid { return nil }
            let name = w[kCGWindowOwnerName as String] as? String ?? "?"
            return Target(key: "window \(id)") {
                let app = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(app, 0.3)
                for win in (attr(app, kAXWindowsAttribute as String) as? [AXUIElement]) ?? [] {
                    guard let pv = attr(win, kAXPositionAttribute as String), let sv = attr(win, kAXSizeAttribute as String),
                          CFGetTypeID(pv) == AXValueGetTypeID(), CFGetTypeID(sv) == AXValueGetTypeID() else { continue }
                    var o = CGPoint.zero, s = CGSize.zero
                    AXValueGetValue(pv as! AXValue, .cgPoint, &o); AXValueGetValue(sv as! AXValue, .cgSize, &s)
                    if abs(o.x - b.minX) < 2, abs(o.y - b.minY) < 2, abs(s.width - b.width) < 2, abs(s.height - b.height) < 2 {
                        AXUIElementSetAttributeValue(win, kAXMainAttribute as CFString, kCFBooleanTrue)
                        AXUIElementPerformAction(win, kAXRaiseAction as CFString)
                        break
                    }
                }
                front(pid)
                print("drag: drag raised window of \(name)")
            }
        }
        return nil
    }
}
