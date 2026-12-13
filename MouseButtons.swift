import AppKit
import Carbon.HIToolbox

// Back and forward with a mouse's side buttons. Browsers like Chrome and Firefox already understand these
// buttons, but Finder, Safari and most Apple apps ignore them. In those apps the buttons press the app's own
// Back / Forward menu item (the one on Command + [ and Command + ]). Pressing the menu item instead of sending
// the keys keeps it working on every keyboard layout and language. Every other app gets the buttons untouched.
enum MouseButtons {
    static var enabled = Pref.bool("sideButtonsOn", default: true) { didSet { Pref.set(enabled, "sideButtonsOn"); update() } }
    // Apps whose Command + [ / ] means Back / Forward (in text editors it would shift lines instead).
    static let apps: Set<String> = ["com.apple.finder", "com.apple.Safari", "com.apple.SafariTechnologyPreview",
                                    "com.apple.systempreferences", "com.apple.AppStore", "com.apple.Music"]
    private static var tap: CFMachPort?
    private static var appInFront = false { didSet { if appInFront != oldValue { update() } } }

    // Mouse buttons only pass through this app while a listed app is in front.
    private static var needed: Bool { enabled && appInFront }
    private static func update() { if let tap { CGEvent.tapEnable(tap: tap, enable: needed) } }

    static func start() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            appInFront = apps.contains((note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier ?? "")
        }
        appInFront = apps.contains(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "")

        let mask = CGEventMask(1 << CGEventType.otherMouseDown.rawValue) | CGEventMask(1 << CGEventType.otherMouseUp.rawValue)
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: { _, type, event, _ in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if MouseButtons.needed, let tap = MouseButtons.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            // Button 3 is "back" (the 4th button), button 4 is "forward".
            let button = event.getIntegerValueField(.mouseEventButtonNumber)
            guard button == 3 || button == 4, let app = NSWorkspace.shared.frontmostApplication,
                  let id = app.bundleIdentifier, MouseButtons.apps.contains(id) else { return Unmanaged.passUnretained(event) }
            if type == .otherMouseDown {
                let pid = app.processIdentifier
                // Menus are read after the click is handed back, so a slow app never holds up the mouse.
                DispatchQueue.main.async { MouseButtons.pressMenuItem(pid: pid, key: button == 3 ? "[" : "]") }
            }
            return nil  // the app ignores these buttons anyway; the menu item does the work
        }, userInfo: nil) else { print("mouse buttons: could not watch the mouse"); return }
        tap = t
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
        update()
    }

    // Presses the enabled menu item whose shortcut is Command + `key` (no other modifier keys).
    @discardableResult
    static func pressMenuItem(pid: pid_t, key: String) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        guard let bar = axElement(app, kAXMenuBarAttribute) else { return false }
        // macOS moves shortcuts like ⌘[ to another key on some keyboard layouts (Hungarian, German…), so the menu
        // may show a different character. Match "[" itself, the character the "[" key types on this layout,
        // or the "[" key's position.
        let code = key == "[" ? kVK_ANSI_LeftBracket : kVK_ANSI_RightBracket
        let wanted = Set([key, layoutChar(code)].compactMap { $0?.lowercased() })
        for top in axChildren(bar) {
            for menu in axChildren(top) {
                for item in axChildren(menu) {
                    let char = axString(item, kAXMenuItemCmdCharAttribute)?.lowercased()
                    let vkey = axNumber(item, kAXMenuItemCmdVirtualKeyAttribute)
                    guard char.map(wanted.contains) == true || (char == nil && vkey == code),
                          axNumber(item, kAXMenuItemCmdModifiersAttribute) == 0,
                          axNumber(item, kAXEnabledAttribute) == 1 else { continue }
                    return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
                }
            }
        }
        return false
    }
}

// The character a key types on the current keyboard layout, without modifier keys.
func layoutChar(_ keyCode: Int) -> String? {
    guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
          let ptr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
    let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
    var dead: UInt32 = 0, length = 0
    var chars = [UniChar](repeating: 0, count: 4)
    let status = data.withUnsafeBytes { raw -> OSStatus in
        guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return -1 }
        return UCKeyTranslate(layout, UInt16(keyCode), UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
                              OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, chars.count, &length, &chars)
    }
    return status == noErr && length > 0 ? String(utf16CodeUnits: chars, count: length) : nil
}

// Small Accessibility readers that check every value's type instead of assuming it.
func axValue(_ el: AXUIElement, _ attr: String) -> CFTypeRef? {
    var ref: CFTypeRef?
    return AXUIElementCopyAttributeValue(el, attr as CFString, &ref) == .success ? ref : nil
}
func axElement(_ el: AXUIElement, _ attr: String) -> AXUIElement? {
    guard let v = axValue(el, attr), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
    return (v as! AXUIElement)  // type checked on the line above
}
func axChildren(_ el: AXUIElement) -> [AXUIElement] {
    guard let list = axValue(el, kAXChildrenAttribute) as? [CFTypeRef] else { return [] }
    return list.compactMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }  // type checked first
}
func axString(_ el: AXUIElement, _ attr: String) -> String? { axValue(el, attr) as? String }
func axNumber(_ el: AXUIElement, _ attr: String) -> Int? { (axValue(el, attr) as? NSNumber)?.intValue }
