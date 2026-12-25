import AppKit
import Carbon.HIToolbox

// Window snapping: moves the window you're using to a half, quarter or third of the screen it's on, or to the next
// screen. The shortcuts are in Commands.swift. Pressing left, right, top or bottom again makes that side a third,
// then two thirds, then a half again.
enum Snap: CaseIterable {
    case left, right, top, bottom, topLeft, topRight, bottomLeft, bottomRight, firstThird, centerThird, lastThird, full
    case prevScreen, nextScreen

    var isHalf: Bool { [.left, .right, .top, .bottom].contains(self) }
}

// Where a window goes inside `area` (top-left origin, the Accessibility coordinate system). `share` is how much of
// the screen a side takes.
func snapRect(_ snap: Snap, in a: CGRect, share: CGFloat = 0.5) -> CGRect {
    // Edges are rounded, not sizes, so neighbours always meet exactly.
    func part(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) -> CGRect {
        let l = (a.width * x0).rounded(), r = (a.width * x1).rounded(), t = (a.height * y0).rounded(), b = (a.height * y1).rounded()
        return CGRect(x: a.minX + l, y: a.minY + t, width: r - l, height: b - t)
    }
    let third: CGFloat = 1.0 / 3
    return switch snap {
    case .left: part(0, 0, share, 1)
    case .right: part(1 - share, 0, 1, 1)
    case .top: part(0, 0, 1, share)
    case .bottom: part(0, 1 - share, 1, 1)
    case .topLeft: part(0, 0, 0.5, 0.5)
    case .topRight: part(0.5, 0, 1, 0.5)
    case .bottomLeft: part(0, 0.5, 0.5, 1)
    case .bottomRight: part(0.5, 0.5, 1, 1)
    case .firstThird: part(0, 0, third, 1)
    case .centerThird: part(third, 0, 2 * third, 1)
    case .lastThird: part(2 * third, 0, 1, 1)
    case .full, .prevScreen, .nextScreen: a
    }
}

// Leaves `gap` points around a tile: all of it at the screen's edges, half on each side between two windows.
func gapped(_ r: CGRect, in a: CGRect, gap: CGFloat) -> CGRect {
    guard gap > 0 else { return r }
    let side = { (edge: CGFloat, limit: CGFloat) in abs(edge - limit) < 1 ? gap : gap / 2 }
    let l = side(r.minX, a.minX), t = side(r.minY, a.minY), rt = side(r.maxX, a.maxX), b = side(r.maxY, a.maxY)
    return CGRect(x: r.minX + l, y: r.minY + t, width: r.width - l - rt, height: r.height - t - b)
}

// Moves `frame` from one screen area to another, keeping its relative position and size.
func moveRect(_ frame: CGRect, from a: CGRect, to b: CGRect) -> CGRect {
    let sx = b.width / a.width, sy = b.height / a.height
    return CGRect(x: b.minX + (frame.minX - a.minX) * sx, y: b.minY + (frame.minY - a.minY) * sy,
                  width: frame.width * sx, height: frame.height * sy)
}

enum WindowSnap {
    static var enabled = Pref.bool("snapOn", default: true) { didSet { Pref.set(enabled, "snapOn"); apply() } }
    static var cycles = Pref.bool("snapCycles", default: true) { didSet { Pref.set(cycles, "snapCycles") } }
    static var gap = CGFloat(Pref.float("windowGap", default: 0)) { didSet { Pref.set(Float(gap), "windowGap") } }

    static func apply() { Commands.shared.apply() }

    // A screen's usable area (without menu bar and Dock) in Accessibility coordinates.
    static func area(_ screen: NSScreen) -> CGRect {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let vf = screen.visibleFrame
        return CGRect(x: vf.minX, y: primaryHeight - vf.maxY, width: vf.width, height: vf.height)
    }

    static func screen(of frame: CGRect) -> NSScreen? {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let center = NSPoint(x: frame.midX, y: primaryHeight - frame.midY)  // back to Cocoa coordinates
        return NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main
    }

    // Where each window was before it was first snapped, and where it was put. If it's no longer there, it was
    // moved by hand since, so that new place is what "put back" should return to.
    private static var moved: [(window: AXUIElement, original: CGRect, placed: CGRect)] = []
    private static func place(_ w: AXUIElement, from now: CGRect, to target: CGRect) {
        let i = moved.firstIndex { CFEqual($0.window, w) }
        let old = i.map { moved.remove(at: $0) }
        setFrame(w, target)
        let original = old.map { near($0.placed, now) ? $0.original : now } ?? now
        moved.append((w, original, frameOf(w) ?? target))  // some apps round the size, so remember what they did
        if moved.count > 30 { moved.removeFirst() }
    }
    static func near(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 3 && abs(a.minY - b.minY) < 3 && abs(a.width - b.width) < 3 && abs(a.height - b.height) < 3
    }

    private static func current() -> (window: AXUIElement, frame: CGRect, screen: NSScreen)? {
        guard AXIsProcessTrusted() else { HUD.show("Allow Accessibility first", red: true); return nil }
        guard let w = focusedWindow(), let frame = frameOf(w), let here = screen(of: frame) else { return nil }
        return (w, frame, here)
    }

    // Puts the window back where it was before snapping.
    static func restore() {
        guard let (w, frame, _) = current() else { return }
        guard let i = moved.firstIndex(where: { CFEqual($0.window, w) }), near(moved[i].placed, frame) else { HUD.show("Nothing to put back"); return }
        setFrame(w, moved.remove(at: i).original)
    }

    // Same size (or as much of it as fits), in the middle of the screen.
    static func centre() {
        guard let (w, frame, here) = current() else { return }
        let a = area(here), width = min(frame.width, a.width), height = min(frame.height, a.height)
        place(w, from: frame, to: CGRect(x: (a.midX - width / 2).rounded(), y: (a.midY - height / 2).rounded(), width: width, height: height))
    }

    // Fill the screen, and on a second press put the window back where it was. A window that was already filling
    // the screen before becomes a centred one instead.
    static func toggleFill() {
        guard let (w, frame, here) = current() else { return }
        let a = area(here)
        guard fills(frame, a) else { place(w, from: frame, to: gapped(a, in: a, gap: gap)); return }
        let i = moved.firstIndex { CFEqual($0.window, w) }
        let original = i.map { moved.remove(at: $0).original }
        setFrame(w, original.flatMap { fills($0, a) ? nil : $0 } ?? centred(in: a))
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

    // The size after `share` when the same side is pressed again: half, third, two thirds, half...
    static func nextShare(_ share: CGFloat) -> CGFloat { share == 0.5 ? 1.0 / 3 : share < 0.5 ? 2.0 / 3 : 0.5 }
    private static var last: (window: AXUIElement, snap: Snap, share: CGFloat, placed: CGRect)?

    static func perform(_ snap: Snap) {
        guard let (w, frame, here) = current() else { return }
        let a = area(here)
        switch snap {
        case .prevScreen, .nextScreen:
            let screens = NSScreen.screens.sorted { $0.frame.minX < $1.frame.minX }
            guard screens.count > 1, let i = screens.firstIndex(of: here) else { HUD.show("There's only one screen"); return }
            let j = (i + (snap == .nextScreen ? 1 : screens.count - 1)) % screens.count
            place(w, from: frame, to: moveRect(frame, from: a, to: area(screens[j])))
        default:
            var share: CGFloat = 0.5
            if cycles, snap.isHalf, let l = last, CFEqual(l.window, w), l.snap == snap, near(l.placed, frame) { share = nextShare(l.share) }
            place(w, from: frame, to: gapped(snapRect(snap, in: a, share: share), in: a, gap: gap))
            last = (w, snap, share, moved.last?.placed ?? frame)
        }
    }
}
