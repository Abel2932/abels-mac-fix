import AppKit
import Carbon.HIToolbox

// Cut and paste files in Finder, like on Windows: Command + X marks the selected files, Command + V in another
// folder moves them there. While you rename a file or type in a search field, both keys work on text as usual.
// The keys are only taken while Finder is the app in front.
//
// Copy a file's path: Option + Command + P copies the full path of the selected files (one per line), using
// Finder's own "Copy as Pathname". It replaces Finder's shortcut for View > Show Path Bar (the menu still works).
enum FinderCut {
    static var enabled = Pref.bool("finderCutOn", default: true) { didSet { Pref.set(enabled, "finderCutOn"); update() } }
    static var pathOn = Pref.bool("finderPathOn", default: true) { didSet { Pref.set(pathOn, "finderPathOn"); update() } }
    private static var ids: [UInt32] = []
    private static var registered = (cut: false, path: false)
    private static var cutCount = -1  // the clipboard's change count right after a cut, -1 when nothing is cut
    private static var observer: NSObjectProtocol?

    static func start() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in update() }
        update()
    }

    private static func update() {
        let finder = AXIsProcessTrusted() && NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
        let want = (cut: enabled && finder, path: pathOn && finder)
        if want == registered { return }
        ids.forEach(HotKeys.unregister)
        ids = []
        registered = want
        if want.cut {
            if let id = HotKeys.register(kVK_ANSI_X, cmdKey, cut) { ids.append(id) }
            if let id = HotKeys.register(kVK_ANSI_V, cmdKey, paste) { ids.append(id) }
        }
        if want.path, let id = HotKeys.register(kVK_ANSI_P, cmdKey | optionKey, copyPath) { ids.append(id) }
    }

    private static func copyPath() {
        if typingText() { press(kVK_ANSI_P, [.maskCommand, .maskAlternate]); return }
        press(kVK_ANSI_C, [.maskCommand, .maskAlternate])  // Finder's own "Copy as Pathname"
    }

    private static func cut() {
        if typingText() { passThrough(kVK_ANSI_X); return }
        let before = NSPasteboard.general.changeCount
        press(kVK_ANSI_C, [.maskCommand])
        // Remember the cut once Finder has put the files on the clipboard.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            let now = NSPasteboard.general.changeCount
            cutCount = now != before && hasFiles() ? now : -1
        }
    }

    private static func paste() {
        // Only the files cut here are moved; anything copied since is pasted normally.
        if cutCount == NSPasteboard.general.changeCount, hasFiles(), !typingText() {
            cutCount = -1
            press(kVK_ANSI_V, [.maskCommand, .maskAlternate])  // Finder's own "Move Item Here"
        } else {
            passThrough(kVK_ANSI_V)
        }
    }

    private static func hasFiles() -> Bool {
        NSPasteboard.general.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    }

    // True while the cursor is in a text field (renaming a file, the search field), where the keys edit text.
    private static func typingText() -> Bool {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return true }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &ref) == .success,
              let ref, CFGetTypeID(ref) == AXUIElementGetTypeID() else { return false }
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(ref as! AXUIElement, kAXRoleAttribute as CFString, &role)
        return ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role as? String ?? "")
    }

    // Hands the key to Finder untouched.
    private static func passThrough(_ key: Int) { press(key, [.maskCommand]) }

    // Sends a key straight to Finder. Going through the system instead would swap the modifier keys for the
    // ones really held, and the app would catch its own key press.
    private static func press(_ code: Int, _ flags: CGEventFlags) {
        guard let finder = NSWorkspace.shared.frontmostApplication, finder.bundleIdentifier == "com.apple.finder" else { return }
        let pid = finder.processIdentifier
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down) else { continue }
            e.flags = flags
            e.postToPid(pid)
        }
    }
}
