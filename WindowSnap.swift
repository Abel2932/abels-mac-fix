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

    // Fill the screen, and on a second press put the window back where it was. Windows that were already
    // filling the screen before (no remembered size) go back to a centred window instead.
    private static var beforeFill: [(window: AXUIElement, frame: CGRect)] = []
    static func toggleFill() {
        guard AXIsProcessTrusted(), let w = focusedWindow(), let frame = frameOf(w), let here = screen(of: frame) else { return }
        let a = area(here)
        let i = beforeFill.firstIndex { CFEqual($0.window, w) }
        if fills(frame, a) {
            let back = i.map { beforeFill[$0].frame } ?? centred(in: a)
            if let i { beforeFill.remove(at: i) }
            setFrame(w, back)
        } else {
            if let i { beforeFill.remove(at: i) }
            beforeFill.append((w, frame))
            if beforeFill.count > 20 { beforeFill.removeFirst() }
            setFrame(w, a)
        }
    }

    // A window two-thirds the size of `a`, in its middle.
    static func centred(in a: CGRect) -> CGRect {
        let w = (a.width * 2 / 3).rounded(), h = (a.height * 2 / 3).rounded()
        return CGRect(x: (a.midX - w / 2).rounded(), y: (a.midY - h / 2).rounded(), width: w, height: h)
    }

    // Split screen swap: only when the focused window fills one half of its screen and another window fills
    // the other half; then the two trade places. Grids, full-screen and free-floating windows are left alone.
    static func swapHalves() {
        guard AXIsProcessTrusted(), let w = focusedWindow(), let frame = frameOf(w), let here = screen(of: frame) else { return }
        let a = area(here)
        let mine = snapRect(.left, in: a), theirs = snapRect(.right, in: a)
        let (myHalf, otherHalf) = fills(frame, mine) ? (mine, theirs) : fills(frame, theirs) ? (theirs, mine) : (CGRect.null, CGRect.null)
        guard !myHalf.isNull else { return }
        let partner = movableWindows().filter { !CFEqual($0, w) }
            .compactMap { win in frameOf(win).map { (win, $0) } }
            .first { fills($0.1, otherHalf) }
        guard let (win, otherFrame) = partner else { return }
        setFrame(w, otherFrame)
        setFrame(win, frame)
    }

    // A window "fills" a half when each covers at least 90% of the other (allows for apps that round their size).
    static func fills(_ window: CGRect, _ half: CGRect) -> Bool {
        overlap(window, half) >= 0.9 && overlap(half, window) >= 0.9
    }

    // How much of `b` the rectangle `a` covers, from 0 to 1.
    static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let i = a.intersection(b)
        return i.isNull || b.isEmpty ? 0 : (i.width * i.height) / (b.width * b.height)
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
