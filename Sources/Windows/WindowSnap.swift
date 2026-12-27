import AppKit
import Carbon.HIToolbox

// Window snapping: moves the window you're using to a half, quarter or third of the screen it's on, or to the next
// screen. The shortcuts are in Commands.swift. Pressing left, right, top or bottom again makes that side a third,
// then two thirds, then a half again, and the window on the other side (or the next one behind) fills the rest.
enum Snap: CaseIterable {
    case left, right, top, bottom, topLeft, topRight, bottomLeft, bottomRight, firstThird, centerThird, lastThird, full
    case prevScreen, nextScreen

    var opposite: Snap? {
        switch self {
        case .left: .right
        case .right: .left
        case .top: .bottom
        case .bottom: .top
        default: nil
        }
    }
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
    static var pairs = Pref.bool("snapPairs", default: true) { didSet { Pref.set(pairs, "snapPairs") } }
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
    @discardableResult
    private static func place(_ w: AXUIElement, from now: CGRect, to target: CGRect) -> CGRect {
        let i = moved.firstIndex { CFEqual($0.window, w) }
        let old = i.map { moved.remove(at: $0) }
        setFrame(w, target)
        let original = old.map { near($0.placed, now) ? $0.original : now } ?? now
        let got = settled(w, from: now, to: target)  // some apps round the size, so remember what they did
        moved.append((w, original, got))
        if moved.count > 30 { moved.removeFirst() }
        return got
    }
    // Where the window ended up. Some apps take a moment to resize, so give one that hasn't moved yet a little time.
    private static func settled(_ w: AXUIElement, from now: CGRect, to target: CGRect) -> CGRect {
        var got = frameOf(w) ?? target
        for _ in 0..<8 where near(got, now) && !near(target, now) { usleep(15_000); got = frameOf(w) ?? target }
        return got
    }
    static func near(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 3 && abs(a.minY - b.minY) < 3 && abs(a.width - b.width) < 3 && abs(a.height - b.height) < 3
    }

    // For saved layouts: puts any window somewhere, and says where it was and where it ended up.
    static func put(_ w: AXUIElement, at target: CGRect) -> (before: CGRect, placed: CGRect)? {
        frameOf(w).map { ($0, near($0, target) ? $0 : place(w, from: $0, to: target)) }
    }

    private static func current() -> (window: AXUIElement, frame: CGRect, screen: NSScreen)? {
        guard AXIsProcessTrusted() else { HUD.show("Allow Accessibility first", red: true); return nil }
        guard let w = focusedWindow(), let frame = frameOf(w), let here = screen(of: frame) else { return nil }
        return (w, frame, here)
    }

    // For every kind of undo: where the window was, unless the screen it was on has been unplugged since.
    static func putBack(_ w: AXUIElement, _ frame: CGRect) {
        guard let main = NSScreen.screens.first else { return }
        let screens = NSScreen.screens.map { CGRect(x: $0.frame.minX, y: main.frame.height - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) }
        setFrame(w, reachable(frame, on: screens, else: area(main)))
    }
    // The frame itself if enough of its title bar to grab is on a screen, otherwise the middle of `main`.
    static func reachable(_ r: CGRect, on screens: [CGRect], else main: CGRect) -> CGRect {
        let bar = CGRect(x: r.minX, y: r.minY, width: r.width, height: 28)
        if screens.contains(where: { let i = $0.intersection(bar); return i.width >= min(80, r.width) && i.height >= 10 }) { return r }
        let w = min(r.width, main.width), h = min(r.height, main.height)
        return CGRect(x: (main.midX - w / 2).rounded(), y: (main.midY - h / 2).rounded(), width: w, height: h)
    }

    // Puts the window back where it was before snapping.
    static func restore() {
        guard let (w, frame, _) = current() else { return }
        guard let i = moved.firstIndex(where: { CFEqual($0.window, w) }), near(moved[i].placed, frame) else { HUD.show("Nothing to put back"); return }
        putBack(w, moved.remove(at: i).original)
        // The window that was moved along with it goes back too, if it's still where it was put.
        guard let l = last, CFEqual(l.window, w), let other = l.other, let now = frameOf(other),
              let j = moved.firstIndex(where: { CFEqual($0.window, other) }), near(moved[j].placed, now) else { return }
        putBack(other, moved.remove(at: j).original)
        last = nil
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
        putBack(w, original.flatMap { fills($0, a) ? nil : $0 } ?? centred(in: a))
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
    private static var last: (window: AXUIElement, snap: Snap, share: CGFloat, placed: CGRect, at: Date, other: AXUIElement?)?

    // How much of the screen a window on this side takes, if it sits exactly on a half, third or two thirds.
    static func share(of frame: CGRect, _ snap: Snap, in a: CGRect) -> CGFloat? {
        [0.5, 1.0 / 3, 2.0 / 3].first { near(frame, gapped(snapRect(snap, in: a, share: $0), in: a, gap: gap)) }
    }

    // What's left of the screen next to a window that sits on one side of it.
    static func rest(_ snap: Snap, of f: CGRect, in a: CGRect) -> CGRect {
        let side = { (edge: CGFloat, limit: CGFloat) in max(0, (edge - limit) * (edge > limit ? 1 : -1) + gap / 2) }
        return switch snap {
        case .left: gapped(CGRect(x: a.minX + side(f.maxX, a.minX), y: a.minY, width: a.maxX - a.minX - side(f.maxX, a.minX), height: a.height), in: a, gap: gap)
        case .right: gapped(CGRect(x: a.minX, y: a.minY, width: a.width - side(f.minX, a.maxX), height: a.height), in: a, gap: gap)
        case .top: gapped(CGRect(x: a.minX, y: a.minY + side(f.maxY, a.minY), width: a.width, height: a.height - side(f.maxY, a.minY)), in: a, gap: gap)
        case .bottom: gapped(CGRect(x: a.minX, y: a.minY, width: a.width, height: a.height - side(f.minY, a.maxY)), in: a, gap: gap)
        default: a
        }
    }

    // The other resizable windows you can see on this screen, front to back.
    private static func behind(_ w: AXUIElement, on screen: NSScreen) -> [(window: AXUIElement, frame: CGRect)] {
        let all = movableWindows().filter { !CFEqual($0, w) }.compactMap { win in frameOf(win).map { (window: win, frame: $0) } }
            .filter { self.screen(of: $0.frame) == screen }
        let resizable = { (w: AXUIElement) -> Bool in
            var can = DarwinBoolean(false)
            return AXUIElementIsAttributeSettable(w, kAXSizeAttribute as CFString, &can) == .success && can.boolValue
        }
        return frontToBack(all).filter { resizable($0.window) }
    }

    static func frontToBack(_ windows: [(window: AXUIElement, frame: CGRect)]) -> [(window: AXUIElement, frame: CGRect)] {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var all = windows, sorted: [(window: AXUIElement, frame: CGRect)] = []
        for one in info where one[kCGWindowLayer as String] as? Int == 0 {
            guard let pid = one[kCGWindowOwnerPID as String] as? pid_t, let dict = one[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: dict),
                  let i = all.firstIndex(where: { var p: pid_t = 0; AXUIElementGetPid($0.window, &p); return p == pid && near($0.frame, r) }) else { continue }
            sorted.append(all.remove(at: i))
        }
        return sorted + all  // the list lags behind a window that was just moved: those come last
    }

    // Puts the window on one side. Pressed again: the next size, and the other window fills the rest.
    private static func side(_ snap: Snap, _ opposite: Snap, _ w: AXUIElement, _ frame: CGRect, _ here: NSScreen) {
        let a = area(here), target = { (s: CGFloat) in gapped(snapRect(snap, in: a, share: s), in: a, gap: gap) }
        // Quick presses count as "again" even if the app is still busy resizing.
        let l = last.flatMap { CFEqual($0.window, w) && $0.snap == snap && (near($0.placed, frame) || Date().timeIntervalSince($0.at) < 1) ? $0 : nil }
        let before = cycles ? l?.share ?? share(of: frame, snap, in: a) : nil
        var size = before.map(nextShare) ?? 0.5
        var got = place(w, from: frame, to: target(size))
        // An app that can't get that small looks as if nothing happened, so go straight on to the next size.
        if before != nil, near(got, frame), !near(target(size), frame) { size = nextShare(size); got = place(w, from: frame, to: target(size)) }
        var other: AXUIElement?
        if cycles, pairs {
            let windows = behind(w, on: here)
            // One that's already on the other side, else (only when pressed again) the next one behind.
            // One that's mostly hidden by others doesn't count.
            let seen = windows.enumerated().filter { i, one in !windows[..<i].contains { overlap($0.frame, one.frame) > 0.5 } }.map(\.element)
            // After a quick press the window it was just paired with stays the one.
            let quick = l.map { Date().timeIntervalSince($0.at) < 1 } ?? false
            let next = l?.other.flatMap { o in (quick ? windows : seen).first { CFEqual($0.window, o) } }
                ?? seen.first { share(of: $0.frame, opposite, in: a) != nil } ?? (before == nil ? nil : seen.first)
            if let next {
                other = next.window
                let want = rest(snap, of: got, in: a), its = place(next.window, from: next.frame, to: want)
                // If that one can't get small enough, it keeps its size at the screen's edge and this one gets less.
                if its.width > want.width + 3 || its.height > want.height + 3 {
                    let kept = CGRect(x: snap == .left ? want.maxX - its.width : want.minX, y: snap == .top ? want.maxY - its.height : want.minY, width: its.width, height: its.height)
                    let fit = place(next.window, from: its, to: kept)
                    got = place(w, from: got, to: rest(opposite, of: fit, in: a))
                }
            }
        }
        last = (w, snap, size, got, Date(), other)
    }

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
            if let opposite = snap.opposite { side(snap, opposite, w, frame, here); return }
            place(w, from: frame, to: gapped(snapRect(snap, in: a), in: a, gap: gap))
            last = nil
        }
    }
}
