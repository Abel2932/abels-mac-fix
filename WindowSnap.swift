import AppKit
import Carbon.HIToolbox

// Window snapping: Control + Option + left/right move the window you're using to half of its screen,
// Control + Option + Return fills the screen, and Control + Option + Command + left/right moves it to the
// next screen. Works on whichever screen the window is on.
enum Snap: CaseIterable {
    case left, right, full, prevScreen, nextScreen

    var keys: (code: Int, mods: Int, label: String) {
        switch self {
        case .left: (kVK_LeftArrow, controlKey | optionKey, "⌃⌥←")
        case .right: (kVK_RightArrow, controlKey | optionKey, "⌃⌥→")
        case .full: (kVK_Return, controlKey | optionKey, "⌃⌥↩")
        case .prevScreen: (kVK_LeftArrow, controlKey | optionKey | cmdKey, "⌃⌥⌘←")
        case .nextScreen: (kVK_RightArrow, controlKey | optionKey | cmdKey, "⌃⌥⌘→")
        }
    }

}

// Where a window goes inside `area` (top-left origin, the Accessibility coordinate system).
func snapRect(_ snap: Snap, in a: CGRect) -> CGRect {
    switch snap {
    case .left: CGRect(x: a.minX, y: a.minY, width: (a.width / 2).rounded(), height: a.height)
    case .right: CGRect(x: a.minX + (a.width / 2).rounded(), y: a.minY, width: a.width - (a.width / 2).rounded(), height: a.height)
    case .full, .prevScreen, .nextScreen: a
    }
}

// Moves `frame` from one screen area to another, keeping its relative position and size.
func moveRect(_ frame: CGRect, from a: CGRect, to b: CGRect) -> CGRect {
    let sx = b.width / a.width, sy = b.height / a.height
    return CGRect(x: b.minX + (frame.minX - a.minX) * sx, y: b.minY + (frame.minY - a.minY) * sy,
                  width: frame.width * sx, height: frame.height * sy)
}

enum WindowSnap {
    static var enabled = Pref.bool("snapOn", default: true) { didSet { Pref.set(enabled, "snapOn"); apply() } }
    private static var ids: [UInt32] = []

    static func apply() {
        ids.forEach(HotKeys.unregister)
        ids = []
        guard enabled else { return }
        for snap in Snap.allCases {
            if let id = HotKeys.register(snap.keys.code, snap.keys.mods, { perform(snap) }) { ids.append(id) }
            else { print("window snapping: \(snap.keys.label) is taken by another app") }
        }
    }

    // A screen's usable area (without menu bar and Dock) in Accessibility coordinates.
    private static func area(_ screen: NSScreen) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let vf = screen.visibleFrame
        return CGRect(x: vf.minX, y: primaryHeight - vf.maxY, width: vf.width, height: vf.height)
    }

    private static func screen(of frame: CGRect) -> NSScreen? {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let center = NSPoint(x: frame.midX, y: primaryHeight - frame.midY)  // back to Cocoa coordinates
        return NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main
    }

    static func perform(_ snap: Snap) {
        guard AXIsProcessTrusted(), let w = focusedWindow(), let frame = frameOf(w), let here = screen(of: frame) else { return }
        let from = area(here)
        switch snap {
        case .prevScreen, .nextScreen:
            let screens = NSScreen.screens.sorted { $0.frame.minX < $1.frame.minX }
            guard screens.count > 1, let i = screens.firstIndex(of: here) else { return }
            let j = (i + (snap == .nextScreen ? 1 : screens.count - 1)) % screens.count
            setFrame(w, moveRect(frame, from: from, to: area(screens[j])))
        default:
            setFrame(w, snapRect(snap, in: from))
        }
    }
}
