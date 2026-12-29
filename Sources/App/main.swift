// Hold Option and slide one finger on the trackpad:
//   left edge up/down   -> screen brightness
//   right edge up/down  -> volume
//   bottom middle L/R   -> keyboard backlight
//   top middle L/R      -> skip back / forward in the playing video or song
// Reads raw touches from Apple's private MultitouchSupport framework and sends
// the same media-key events the F-keys send, so the normal on-screen HUD appears.
import AppKit
import AudioToolbox
import Carbon.HIToolbox
import ServiceManagement

// ---- tuning, changeable from the menu bar (normalized trackpad coords: 0..1, y = 0 is the bottom edge) ----
var edgeWidth: Float = 0.18      // left/right zone width
var bottomHeight: Float = 0.22   // bottom zone height
var stepDistance: Float = 0.05   // finger travel per one brightness/volume step
var trackpadOn = true
var tilingOn = true
var bigSpotFollows = true         // with 3 tiled windows, the one you click takes the big spot

// Media key codes from IOKit's ev_keymap.h
let SOUND_UP: Int32 = 0, SOUND_DOWN: Int32 = 1
let BRIGHTNESS_UP: Int32 = 2, BRIGHTNESS_DOWN: Int32 = 3
let ILLUMINATION_UP: Int32 = 21, ILLUMINATION_DOWN: Int32 = 22
// Not media keys: skipping is sent to the playing app through MediaRemote (see Media.swift).
let SEEK_FORWARD: Int32 = 1001, SEEK_BACK: Int32 = 1002

enum Zone: String, CaseIterable { case left, right, bottom, top, none }

func zoneAt(x: Float, y: Float) -> Zone {
    if x < edgeWidth { return .left }
    if x > 1 - edgeWidth { return .right }
    if y < bottomHeight { return .bottom }
    if y > 1 - bottomHeight { return .top }
    return .none
}

// One step per `stepDistance` of travel; returns key codes to send for this move.
struct Tracker {
    var zone: Zone = .none
    var anchor: Float = 0   // position where the last step was taken

    mutating func begin(x: Float, y: Float) {
        zone = zoneAt(x: x, y: y)
        anchor = zone == .bottom || zone == .top ? x : y
    }

    mutating func move(x: Float, y: Float) -> [Int32] {
        let pos = zone == .bottom || zone == .top ? x : y
        var keys: [Int32] = []
        while pos - anchor >= stepDistance { anchor += stepDistance; keys.append(upKey) }
        while anchor - pos >= stepDistance { anchor -= stepDistance; keys.append(downKey) }
        return keys
    }

    var upKey: Int32 { edges[zone].keys.up }
    var downKey: Int32 { edges[zone].keys.down }
}

// `fine` makes brightness, volume and keyboard light move a quarter step, like Option + Shift + the F-key does.
func pressMediaKey(_ key: Int32, fine: Bool = false) {
    guard key >= 0 else { return }
    if key == SEEK_FORWARD || key == SEEK_BACK { Media.skip(forward: key == SEEK_FORWARD); return }
    let extra = fine ? NSEvent.ModifierFlags([.option, .shift]).rawValue : 0
    for down in [true, false] {
        let flags = NSEvent.ModifierFlags(rawValue: (down ? 0xa00 : 0xb00) | extra)
        let data1 = Int((key << 16) | (down ? 0xa00 : 0xb00))
        NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags,
                           timestamp: 0, windowNumber: 0, context: nil,
                           subtype: 8, data1: data1, data2: -1)?
            .cgEvent?.post(tap: .cghidEventTap)
    }
}

// ---- window tiling: Option + Right Shift tiles every window, again restores them ----
// Grid of `count` equal cells filling `area` (top-left origin, the Accessibility coordinate system).
func gridLayout(count: Int, area: CGRect) -> [CGRect] {
    guard count > 0 else { return [] }
    if count == 3 {  // two stacked on the left, the last (focused) one full height on the right
        let w = area.width / 2, h = area.height / 2
        return [CGRect(x: area.minX, y: area.minY, width: w, height: h),
                CGRect(x: area.minX, y: area.minY + h, width: w, height: h),
                CGRect(x: area.minX + w, y: area.minY, width: w, height: area.height)]
    }
    let cols = Int(ceil(sqrt(Double(count))))
    let rows = Int(ceil(Double(count) / Double(cols)))
    let w = area.width / CGFloat(cols), h = area.height / CGFloat(rows)
    return (0..<count).map { i in
        CGRect(x: area.minX + CGFloat(i % cols) * w, y: area.minY + CGFloat(i / cols) * h, width: w, height: h)
    }
}

// Standard windows of regular apps that are not minimized.
func movableWindows() -> [AXUIElement] {
    var result: [AXUIElement] = []
    for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !app.isHidden {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute as CFString, &ref) == .success,
              let windows = ref as? [AXUIElement] else { continue }
        for w in windows {
            var subrole: CFTypeRef?, minimized: CFTypeRef?
            AXUIElementCopyAttributeValue(w, kAXSubroleAttribute as CFString, &subrole)
            AXUIElementCopyAttributeValue(w, kAXMinimizedAttribute as CFString, &minimized)
            if (subrole as? String) == "AXStandardWindow", (minimized as? Bool) != true { result.append(w) }
        }
    }
    return result
}

func frameOf(_ w: AXUIElement) -> CGRect? {
    var p: CFTypeRef?, s: CFTypeRef?
    guard AXUIElementCopyAttributeValue(w, kAXPositionAttribute as CFString, &p) == .success,
          AXUIElementCopyAttributeValue(w, kAXSizeAttribute as CFString, &s) == .success else { return nil }
    // Values come from other apps, so check their type instead of assuming it.
    guard let p, let s, CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
    var pt = CGPoint.zero, sz = CGSize.zero
    guard AXValueGetValue(p as! AXValue, .cgPoint, &pt), AXValueGetValue(s as! AXValue, .cgSize, &sz) else { return nil }
    return CGRect(origin: pt, size: sz)
}

func setFrame(_ w: AXUIElement, _ r: CGRect) {
    var pt = r.origin, sz = r.size
    // Size, position, then size again: some apps refuse a size until they have moved.
    AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &sz)!)
    AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &pt)!)
    AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &sz)!)
}

var savedFrames: [(window: AXUIElement, frame: CGRect)] = []
var tiled = false

func focusedWindow() -> AXUIElement? {
    guard let front = NSWorkspace.shared.frontmostApplication else { return nil }
    var ref: CFTypeRef?
    AXUIElementCopyAttributeValue(AXUIElementCreateApplication(front.processIdentifier), kAXFocusedWindowAttribute as CFString, &ref)
    guard let ref, CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
    return (ref as! AXUIElement)
}

// Move the window you're using to the end of the list, so it gets the big right-hand cell.
// Returns true if the order changed.
@discardableResult func focusedLast() -> Bool {
    guard let f = focusedWindow(), let i = savedFrames.firstIndex(where: { CFEqual($0.window, f) }),
          i != savedFrames.count - 1 else { return false }
    savedFrames.append(savedFrames.remove(at: i))
    return true
}

var tileScreen: NSScreen?  // the screen the tiles are on, so clicking around on another one doesn't move them

func applyTiles() {
    guard let screen = tileScreen else { return }
    let area = WindowSnap.area(screen)
    for (s, cell) in zip(savedFrames, gridLayout(count: savedFrames.count, area: area)) {
        setFrame(s.window, gapped(cell, in: area, gap: WindowSnap.gap))
    }
}

var focusTimer: Timer?

// With 3 windows, whichever one you click into swaps into the big right-hand spot, unless that's switched off.
func updateFocusTimer() {
    focusTimer?.invalidate(); focusTimer = nil
    guard tiled, bigSpotFollows, savedFrames.count == 3 else { return }
    focusTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in
        if focusedLast() { applyTiles() }
    }
    focusTimer?.tolerance = 0.1
}

func toggleTiling() {
    if tiled {
        for s in savedFrames { WindowSnap.putBack(s.window, s.frame) }
        savedFrames = []; tiled = false
    } else {
        guard AXIsProcessTrusted() else { HUD.show("Allow Accessibility first", red: true); return }
        // Only the screen you're working on; windows on other screens stay where they are.
        tileScreen = focusedWindow().flatMap(frameOf).flatMap(WindowSnap.screen(of:)) ?? NSScreen.main
        savedFrames = movableWindows().compactMap { w in frameOf(w).map { (window: w, frame: $0) } }
            .filter { WindowSnap.screen(of: $0.frame) == tileScreen }
        guard !savedFrames.isEmpty else { HUD.show("No windows to fit"); return }
        focusedLast()
        applyTiles()
        tiled = true
    }
    updateFocusTimer()
}

var rightShiftHeld = false
var keyTap: CFMachPort?
// Whether Right Shift is down, from the event itself (IOKit's NX_DEVICERSHIFTKEYMASK), so a missed press or
// release can't leave it the wrong way round.
func rightShiftDown(_ flags: CGEventFlags) -> Bool { flags.rawValue & 0x4 != 0 }
let keyCallback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let t = keyTap { CGEvent.tapEnable(tap: t, enable: true) }
        return nil
    }
    if type == .flagsChanged, event.getIntegerValueField(.keyboardEventKeycode) == 60 {
        let was = rightShiftHeld
        rightShiftHeld = rightShiftDown(event.flags)
        if rightShiftHeld, !was, tilingOn, event.flags.contains(.maskAlternate) { DispatchQueue.main.async { toggleTiling() } }
    }
    return Unmanaged.passUnretained(event)
}

// ---- self-check: `abels-mac-fix --test` (abels-mac-fix in the app) ----
if CommandLine.arguments.contains("--test") {
    assert(zoneAt(x: 0.05, y: 0.5) == .left)
    // One-handed tiling: only the right Option key alone, with an arrow
    let rOpt = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40), lOpt = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x20)
    assert(OneHandTiling.isOurs(keycode: 123, flags: rOpt))
    assert(OneHandTiling.isOurs(keycode: 125, flags: rOpt))
    assert(WindowSnap.overlap(CGRect(x: 0, y: 0, width: 50, height: 100), CGRect(x: 0, y: 0, width: 50, height: 100)) == 1)
    assert(WindowSnap.overlap(CGRect(x: 0, y: 0, width: 25, height: 100), CGRect(x: 0, y: 0, width: 50, height: 100)) == 0.5)
    assert(WindowSnap.overlap(CGRect(x: 60, y: 0, width: 40, height: 100), CGRect(x: 0, y: 0, width: 50, height: 100)) == 0)
    let half = CGRect(x: 0, y: 0, width: 500, height: 800)
    assert(WindowSnap.fills(CGRect(x: 0, y: 0, width: 498, height: 795), half))      // snapped half, rounded by the app
    assert(!WindowSnap.fills(CGRect(x: 0, y: 0, width: 1000, height: 800), half))    // full screen
    assert(!WindowSnap.fills(CGRect(x: 0, y: 0, width: 250, height: 400), half))     // grid cell
    assert(WindowSnap.centred(in: CGRect(x: 0, y: 25, width: 1200, height: 900)) == CGRect(x: 200, y: 175, width: 800, height: 600))
    assert(!OneHandTiling.isOurs(keycode: 123, flags: lOpt))
    assert(!OneHandTiling.isOurs(keycode: 123, flags: CGEventFlags(rawValue: rOpt.rawValue | 0x20)))
    assert(!OneHandTiling.isOurs(keycode: 123, flags: rOpt.union(.maskShift)))
    assert(!OneHandTiling.isOurs(keycode: 123, flags: rOpt.union(.maskCommand)))
    assert(!OneHandTiling.isOurs(keycode: 0, flags: rOpt))
    assert(zoneAt(x: 0.95, y: 0.5) == .right)
    assert(zoneAt(x: 0.5, y: 0.1) == .bottom)
    assert(zoneAt(x: 0.5, y: 0.5) == .none)
    assert(zoneAt(x: 0.5, y: 0.9) == .top)
    var top = Tracker()
    top.begin(x: 0.5, y: 0.9)
    assert(top.move(x: 0.61, y: 0.9) == [SEEK_FORWARD, SEEK_FORWARD])
    assert(top.move(x: 0.55, y: 0.9) == [SEEK_BACK])
    var t = Tracker(); t.begin(x: 0.05, y: 0.2)
    assert(t.move(x: 0.05, y: 0.31) == [BRIGHTNESS_UP, BRIGHTNESS_UP])
    assert(t.move(x: 0.05, y: 0.24) == [BRIGHTNESS_DOWN])
    t.begin(x: 0.5, y: 0.1)
    assert(t.move(x: 0.39, y: 0.1) == [ILLUMINATION_DOWN, ILLUMINATION_DOWN])
    t.begin(x: 0.5, y: 0.5)
    assert(t.move(x: 0.5, y: 0.9).allSatisfy { $0 == -1 })
    let area = CGRect(x: 0, y: 0, width: 300, height: 200)
    let three = gridLayout(count: 3, area: area)
    assert(three.count == 3 && three[0] == CGRect(x: 0, y: 0, width: 150, height: 100))
    assert(three[1] == CGRect(x: 0, y: 100, width: 150, height: 100))
    assert(three[2] == CGRect(x: 150, y: 0, width: 150, height: 200))
    assert(gridLayout(count: 4, area: area)[3] == CGRect(x: 150, y: 100, width: 150, height: 100))
    assert(gridLayout(count: 0, area: area).isEmpty)
    assert(gridLayout(count: 9, area: area).allSatisfy { area.contains($0) })

    // Clipboard: newest first, no duplicates, capped.
    let texts = { (l: [String]) in l.map { ClipItem(text: $0) } }
    assert(Clipboard.adding(ClipItem(text: "b"), to: texts(["a", "b", "c"])).map(\.text) == ["b", "a", "c"])
    assert(Clipboard.adding(ClipItem(text: "x"), to: texts((0..<Clipboard.limit).map(String.init))).count == Clipboard.limit)
    let pic = { (n: UInt8) in ClipItem(png: Data([n]), thumb: nil) }
    let many = (0..<12).reduce([ClipItem]()) { Clipboard.adding(pic(UInt8($1)), to: $0) }
    assert(many.count == Clipboard.imageLimit && many[0].png == Data([11]))          // only the newest images are kept
    assert(Clipboard.adding(pic(3), to: [pic(3), ClipItem(text: "a")]).count == 2)    // same image isn't added twice
    // A copied picture (TIFF, as many apps put it) is kept as a smaller PNG with a thumbnail.
    let scratch = NSPasteboard(name: .init("abels-mac-fix-test-\(getpid())"))
    if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
       let tiff = rep.tiffRepresentation {
        scratch.clearContents(); scratch.setData(tiff, forType: .tiff)
        let item = Clipboard.image(from: scratch)
        assert(item?.png != nil && item!.png!.count < tiff.count && item?.thumb?.size.width == 160)
    }
    scratch.releaseGlobally()
    // A copied image file keeps only a small picture and the file's location.
    let tmpFile = FileManager.default.temporaryDirectory.appendingPathComponent("abels-mac-fix-test-\(getpid()).png")
    if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 640, pixelsHigh: 320, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
       let png = rep.representation(using: .png, properties: [:]), (try? png.write(to: tmpFile)) != nil {
        let item = Clipboard.image(from: tmpFile)
        assert(item?.png == nil && item?.file == tmpFile && item?.thumb?.size.width == 160)
        try? FileManager.default.removeItem(at: tmpFile)
    }
    assert(Clipboard.preview("  hi\nthere  ") == "hi there")

    // Audio: a mic channel first, then the 2-channel tap (interleaved L R L R), into 2 mono output buffers.
    let input = AudioBufferList.allocate(maximumBuffers: 2)
    let micData: [Float] = [9, 9], tapData: [Float] = [1, 2, 3, 4]
    let mic = UnsafeMutablePointer<Float>.allocate(capacity: 2); mic.initialize(from: micData, count: 2)
    let tapBuf = UnsafeMutablePointer<Float>.allocate(capacity: 4); tapBuf.initialize(from: tapData, count: 4)
    input[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 8, mData: mic)
    input[1] = AudioBuffer(mNumberChannels: 2, mDataByteSize: 16, mData: tapBuf)
    let output = AudioBufferList.allocate(maximumBuffers: 2)
    let left = UnsafeMutablePointer<Float>.allocate(capacity: 2), right = UnsafeMutablePointer<Float>.allocate(capacity: 2)
    output[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 8, mData: left)
    output[1] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 8, mData: right)
    mixTap(input.unsafePointer, into: output.unsafeMutablePointer, gain: 0.5)
    assert([left[0], left[1], right[0], right[1]] == [0.5, 1.5, 1, 2])
    // Game scroll fix: Shift + wheel that macOS turned sideways goes back to up/down, without Shift.
    if let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: 0, wheel2: 3, wheel3: 0) {
        e.flags = .maskShift
        fixShiftScroll(e)
        assert(!e.flags.contains(.maskShift))
        assert(e.getIntegerValueField(.scrollWheelEventDeltaAxis1) == 3 && e.getIntegerValueField(.scrollWheelEventDeltaAxis2) == 0)
    }
    if let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: 2, wheel2: 0, wheel3: 0) {
        fixShiftScroll(e)  // no Shift: unchanged
        assert(e.getIntegerValueField(.scrollWheelEventDeltaAxis1) == 2)
    }
    // Reverse mouse scrolling flips a wheel scroll, but not a trackpad scroll (which has a gesture phase).
    if let e = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: 3, wheel2: -1, wheel3: 0) {
        let fixed = e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1), point = e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
        reverseWheel(e)
        assert(e.getIntegerValueField(.scrollWheelEventDeltaAxis1) == -3 && e.getIntegerValueField(.scrollWheelEventDeltaAxis2) == 1)
        // Apps read these two, so they must flip as well (setting the line delta rewrites them).
        assert(e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1) == -fixed && e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == -point)
        e.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2)  // a trackpad gesture in progress
        reverseWheel(e)
        assert(e.getIntegerValueField(.scrollWheelEventDeltaAxis1) == -3)
    }
    // Side buttons: the [ and ] keys type something on the current keyboard layout (ő on Hungarian, ü on German…).
    assert(layoutChar(0x21) != nil && layoutChar(0x1E) != nil)  // the [ and ] key codes
    // Window snapping: halves of a 300 x 200 area at (10, 20); moving between screens keeps relative placement.
    let snapArea = CGRect(x: 10, y: 20, width: 300, height: 200)
    assert(snapRect(.left, in: snapArea) == CGRect(x: 10, y: 20, width: 150, height: 200))
    assert(snapRect(.right, in: snapArea) == CGRect(x: 160, y: 20, width: 150, height: 200))
    assert(moveRect(CGRect(x: 10, y: 20, width: 150, height: 100), from: snapArea,
                    to: CGRect(x: 1000, y: 0, width: 600, height: 400)) == CGRect(x: 1000, y: 0, width: 300, height: 200))
    // Every position stays on the screen; thirds and quarters meet exactly; a side pressed again cycles its size.
    let odd = CGRect(x: 0, y: 25, width: 1511, height: 917)
    for snap in Snap.allCases { assert(odd.contains(snapRect(snap, in: odd))) }
    assert(snapRect(.firstThird, in: odd).maxX == snapRect(.centerThird, in: odd).minX && snapRect(.centerThird, in: odd).maxX == snapRect(.lastThird, in: odd).minX)
    assert(snapRect(.topLeft, in: odd).maxY == snapRect(.bottomLeft, in: odd).minY && snapRect(.topLeft, in: odd).maxX == snapRect(.topRight, in: odd).minX)
    assert(snapRect(.left, in: odd, share: 1.0 / 3) == snapRect(.firstThird, in: odd))
    assert(WindowSnap.nextShare(0.5) == 1.0 / 3 && WindowSnap.nextShare(1.0 / 3) == 2.0 / 3 && WindowSnap.nextShare(2.0 / 3) == 0.5)
    // Gaps: the full gap at the screen's edge, the same distance between two windows, and still seen as a half.
    let gl = gapped(snapRect(.left, in: odd), in: odd, gap: 12), gr = gapped(snapRect(.right, in: odd), in: odd, gap: 12)
    assert(gl.minX == 12 && gl.minY == 37 && gr.minX - gl.maxX == 12 && gr.maxX == odd.maxX - 12)
    assert(WindowSnap.fills(gl, snapRect(.left, in: odd)) && gapped(gl, in: odd, gap: 0) == gl)
    // What's left next to a window is exactly the other side, with and without gaps.
    let wasGap = WindowSnap.gap
    for g: CGFloat in [0, 12] {
        WindowSnap.gap = g
        for (one, two) in [(Snap.left, Snap.right), (.right, .left), (.top, .bottom), (.bottom, .top)] {
            for s: CGFloat in [0.5, 1.0 / 3, 2.0 / 3] {
                let f = gapped(snapRect(one, in: odd, share: s), in: odd, gap: g), o = gapped(snapRect(two, in: odd, share: 1 - s), in: odd, gap: g)
                assert(WindowSnap.near(WindowSnap.rest(one, of: f, in: odd), o)); assert(WindowSnap.share(of: f, one, in: odd) == s)
            }
        }
    }
    WindowSnap.gap = wasGap
    // Undo never puts a window on a screen that's gone, and leaves one alone that can still be reached.
    do {
        let main = CGRect(x: 0, y: 25, width: 1000, height: 775), both = [CGRect(x: 0, y: 0, width: 1000, height: 800), CGRect(x: 1000, y: 0, width: 1920, height: 1080)]
        let there = CGRect(x: 1200, y: 100, width: 600, height: 400), big = CGRect(x: 1000, y: 0, width: 1920, height: 1080), half = CGRect(x: 900, y: 100, width: 600, height: 400)
        assert(WindowSnap.reachable(there, on: both, else: main) == there && WindowSnap.reachable(half, on: [both[0]], else: main) == half)
        assert(WindowSnap.reachable(there, on: [both[0]], else: main) == CGRect(x: 200, y: 213, width: 600, height: 400))
        assert(WindowSnap.reachable(big, on: [both[0]], else: main) == main)
    }
    // Right Shift is read from the event, not counted.
    assert(rightShiftDown(CGEventFlags(rawValue: 0x20004)) && !rightShiftDown(CGEventFlags(rawValue: 0x20002)))
    // Trackpad edges can each do something else, or nothing.
    edges.left = .volume; edges.top = .off
    t.begin(x: 0.05, y: 0.2); assert(t.move(x: 0.05, y: 0.31) == [SOUND_UP, SOUND_UP])
    t.begin(x: 0.5, y: 0.9); assert(t.move(x: 0.61, y: 0.9).allSatisfy { $0 == -1 })
    edges = Edges()
    // Shortcuts: labels, what's safe to take from every app, no two alike, and a removed one stays removed.
    assert(Shortcut(123, controlKey | optionKey).label == "⌃⌥←" && Shortcut(8, cmdKey | optionKey).label == "⌥⌘C")
    assert(!Shortcut(8, cmdKey).isSafe && !Shortcut(9, optionKey).isSafe && !Shortcut(9, optionKey | shiftKey).isSafe)
    assert(Shortcut(8, cmdKey | shiftKey).isSafe && Shortcut(96, 0).isSafe)
    let presets = Commands.all.compactMap(\.preset)
    assert(presets.allSatisfy(\.isSafe) && Set(presets.map(\.stored)).count == presets.count && Set(Commands.all.map(\.id)).count == Commands.all.count)
    let first = Commands.all[0]
    assert(Commands.resolve(first, [:]) == first.preset && Commands.resolve(first, [first.id: [Int]()]) == nil)
    assert(Commands.resolve(first, [first.id: [1, 2]]) == Shortcut(1, 2))
    for c in Commands.all { if NSImage(systemSymbolName: c.symbol, accessibilityDescription: nil) == nil { print("missing symbol \(c.symbol)"); exit(1) } }
    // Quick Actions search.
    assert(QuickActions.matches("left h").first?.id == "left" && QuickActions.matches("lh").first?.id == "left")
    assert(QuickActions.matches("mic").first?.id == "mic" && QuickActions.matches("zzzz").isEmpty)
    assert(QuickActions.matches("", recent: ["mic"]).first?.id == "mic" && QuickActions.matches("").count == Commands.all.count - 1)
    // Clipboard pins: kept past the limit, kept when copied again, and moved to the front.
    var pinned = ClipItem(text: "keep"); pinned.pinned = true
    let full = (0..<Clipboard.limit + 5).reduce([pinned]) { Clipboard.adding(ClipItem(text: "\($1)"), to: $0) }
    assert(full.count == Clipboard.limit + 1 && full.contains { $0.text == "keep" })
    assert(Clipboard.adding(ClipItem(text: "keep"), to: full).first?.pinned == true)
    assert(Clipboard.matches("nope", full).isEmpty && Clipboard.matches("KÉEP", full).map(\.text) == ["keep"])
    assert(Clipboard.matches("", full).first?.text == "keep")
    assert(ClipItem(text: "#ff8800").color != nil && ClipItem(text: "#ff88").color == nil && ClipItem(text: "hello").color == nil)
    // Pinned texts are saved for next time, readable only by this user, and the file goes when nothing is pinned.
    Clipboard.pinsFile = FileManager.default.temporaryDirectory.appendingPathComponent("abels-mac-fix-test-\(getpid())/pins.json")
    let clips = Clipboard()
    clips.setItems(["a", "b"].map { ClipItem(text: $0) })
    clips.togglePin(clips.items[1])
    assert(Clipboard.loadPins().map(\.text) == ["b"] && Clipboard.loadPins()[0].pinned)
    assert((try? FileManager.default.attributesOfItem(atPath: Clipboard.pinsFile.path)[.posixPermissions] as? Int) == 0o600)
    clips.clear(); assert(clips.items.map(\.text) == ["b"])
    clips.remove(clips.items[0]); assert(!FileManager.default.fileExists(atPath: Clipboard.pinsFile.path))
    try? FileManager.default.removeItem(at: Clipboard.pinsFile.deletingLastPathComponent())
    // Layouts: a place survives a different screen size, windows already in place stay, and each gets its own number.
    do {
        let desk = CGRect(x: 0, y: 25, width: 1000, height: 800)
        let half = CGRect(x: 500, y: 25, width: 500, height: 800)
        let spot = Layouts.spot(app: "a", half, on: "s", area: desk)
        assert(Layouts.rect(spot, in: desk) == half && Layouts.rect(spot, in: CGRect(x: 0, y: 0, width: 2000, height: 1000)) == CGRect(x: 1000, y: 0, width: 1000, height: 1000))
        let l1 = CGRect(x: 0, y: 0, width: 5, height: 5), r1 = CGRect(x: 50, y: 0, width: 5, height: 5), far = CGRect(x: 90, y: 90, width: 5, height: 5)
        assert(Layouts.match([l1, r1], [r1, l1]) == [1, 0] && Layouts.match([l1, r1], [r1, far]) == [1, 0] && Layouts.match([l1, r1], [far]) == [0, nil])
        assert((1...9).allSatisfy { Layouts.shortcut(slot: $0)?.isSafe == true } && Layouts.shortcut(slot: 10) == nil && Layouts.shortcut(slot: nil) == nil)
        let kept = Layout(id: "1", name: "Work", slot: 1, spots: [spot])
        let data = try! JSONEncoder().encode([kept])
        assert((try? JSONDecoder().decode([Layout].self, from: data)) == [kept])
    }
    // Updates: only "v<number>.<number>.<number>" tags count, newer means a higher number, and a zip whose
    // signature doesn't check out is refused.
    assert(Updater.version(fromTag: "v1.2.10") == "1.2.10")
    assert(Updater.version(fromTag: "v1.2") == nil && Updater.version(fromTag: "1.2.3") == nil && Updater.version(fromTag: "v1.2.3-beta") == nil)
    assert(Updater.isNewer("1.2.10", than: "1.2.9") && Updater.isNewer("2.0.0", than: "1.9.9"))
    assert(!Updater.isNewer("1.2.2", than: "1.2.2") && !Updater.isNewer("1.2.1", than: "1.2.2"))
    assert(!Updater.verify(zip: Data("zip".utf8), signature: Data(repeating: 1, count: 64), version: "9.9.9"))
    // screen glow: which agent messages need you, and yellow beats green
    let msg = { (o: [String: Any]) in try! JSONSerialization.data(withJSONObject: o) }
    assert(AgentGlow.attention(from: msg(["session_id": "s1", "notification_type": "permission_prompt", "message": "Claude needs your permission to use Bash"])) == "s1")
    assert(AgentGlow.attention(from: msg(["session_id": "s1", "hook_event_name": "PreToolUse", "tool_name": "AskUserQuestion"])) == "s1")
    assert(AgentGlow.attention(from: msg(["session_id": "s1", "notification_type": "idle_prompt"])) == nil)
    assert(AgentGlow.attention(from: msg(["session_id": "s1", "message": "Claude is waiting for your input"])) == nil)
    assert(AgentGlow.attention(from: Data("not json".utf8)) == nil)
    assert(AgentGlow.sessionID(Data("abc-123\n".utf8)) == "abc-123")
    let signal = AgentGlow.split(Data("abc-123\n\n4242".utf8))
    assert(AgentGlow.sessionID(signal.body) == "abc-123" && signal.pid == 4242)
    assert(AgentGlow.split(Data("{\"a\":1}".utf8)).pid == nil)                   // an older signal without a process
    assert(AgentGlow.appPid(getpid()) == nil || AgentGlow.appPid(getpid()) != getpid())  // this test isn't an app
    for h in AgentHook.glowHooks() { assert(h.command.contains("$PPID")) }
    let now = Date()
    assert(AgentGlow.state(waiting: true, doneUntil: now.addingTimeInterval(60), now: now) == .waiting)
    assert(AgentGlow.state(waiting: false, doneUntil: now.addingTimeInterval(60), now: now) == .done)
    assert(AgentGlow.state(waiting: false, doneUntil: now.addingTimeInterval(-1), now: now) == .off)
    // removing the glow hooks keeps everything else
    let other: [String: Any] = ["hooks": [["type": "command", "command": "touch x"]]]
    var hooks: [String: Any] = ["Stop": [other], "Keep": "as is"]
    for h in AgentHook.glowHooks() { hooks[h.event] = (hooks[h.event] as? [Any] ?? []) + [["hooks": [["type": "command", "command": h.command]]]] }
    let cleaned = AgentHook.withoutGlowHooks(hooks)
    assert(Set(cleaned.keys) == ["Stop", "Keep"] && (cleaned["Stop"] as? [Any])?.count == 1)
    // Stay Awake without a timer: far enough ahead to count as "until turned off", small enough for the helper's number check
    let endless = Int(Date().timeIntervalSince1970) + StayAwake.untilTurnedOff * 60
    assert(endless > Int(Date().timeIntervalSince1970) + 365 * 24 * 3600 && String(endless).count < 20)
    print("self-check passed")
    exit(0)
}

// ---- MultitouchSupport (private framework, loaded at runtime) ----
typealias ContactCallback = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
typealias CreateList = @convention(c) () -> Unmanaged<CFArray>
typealias Register = @convention(c) (UnsafeRawPointer, ContactCallback) -> Void
typealias Start = @convention(c) (UnsafeRawPointer, Int32) -> Void

guard let mt = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW),
      let pCreate = dlsym(mt, "MTDeviceCreateList"),
      let pRegister = dlsym(mt, "MTRegisterContactFrameCallback"),
      let pStart = dlsym(mt, "MTDeviceStart") else {
    print("Could not load MultitouchSupport"); exit(1)
}

// Normalized touch position x,y are floats at offsets 32 and 36 of the first MTTouch.
// shortcut: hard-coded private struct layout, re-check if Apple changes it in a future macOS.
let xOffset = 32, yOffset = 36

var tracker = Tracker()
var tracking = false

// Opened as Abel's Mac Fix.app: log to a file, keep one copy running, and start at login.
if Bundle.main.bundleURL.pathExtension == "app" {
    if isatty(STDOUT_FILENO) == 0 { freopen(NSHomeDirectory() + "/Library/Logs/abels-mac-fix.log", "a", stdout) }
    if CommandLine.arguments.contains("--unregister") { try? SMAppService.mainApp.unregister(); exit(0) }
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        .filter { $0.processIdentifier != getpid() }
    if !others.isEmpty { print("Abel's Mac Fix is already running"); exit(0) }
    LoginItem.firstRun()
}
setvbuf(stdout, nil, _IOLBF, 0)  // print lines immediately, even when not in a terminal
// Runs for every trackpad frame while a finger is down, so the cheap checks come first.
let callback: ContactCallback = { _, touches, count, _, _ in
    guard trackpadOn, count == 1, let t = touches,
          CGEventSource.flagsState(.combinedSessionState).contains(.maskAlternate) else { tracking = false; return 0 }
    let x = t.load(fromByteOffset: xOffset, as: Float.self)
    let y = t.load(fromByteOffset: yOffset, as: Float.self)
    if !tracking { tracker.begin(x: x, y: y); tracking = true; return 0 }
    let keys = tracker.move(x: x, y: y)
    if !keys.isEmpty {
        let fine = CGEventSource.flagsState(.combinedSessionState).contains(.maskShift)
        DispatchQueue.main.async { keys.forEach { pressMediaKey($0, fine: fine) } }
    }
    return 0
}

// Watch the keyboard for Option + Right Shift. Needs Input Monitoring permission;
// keeps retrying so it starts working as soon as that's granted, without a restart.
let keyMask = CGEventMask(1 << CGEventType.flagsChanged.rawValue)
func startKeyTap() -> Bool {
    guard CGPreflightListenEventAccess(),
          let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                      eventsOfInterest: keyMask, callback: keyCallback, userInfo: nil) else { return false }
    keyTap = tap
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    return true
}
// The trackpad sliders and Option + Right Shift need Accessibility, so they start once it's granted.
var mtDevices: [AnyObject] = []
func startTrackpadAndKeys() {
    GameScroll.start()
    MouseButtons.start()
    DockClick.start()
    OneHandTiling.apply()
    DragRaise.apply()
    MicMute.apply()
    FinderCut.start()
    if !startKeyTap() {
        CGRequestListenEventAccess()  // shows the Input Monitoring prompt
        print("Option + Right Shift waiting for Input Monitoring permission (System Settings > Privacy & Security > Input Monitoring)")
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { t in
            if startKeyTap() { t.invalidate() }
        }
    }
    mtDevices = unsafeBitCast(pCreate, to: CreateList.self)().takeRetainedValue() as [AnyObject]
    for d in mtDevices {
        let ptr = UnsafeRawPointer(Unmanaged.passUnretained(d).toOpaque())
        unsafeBitCast(pRegister, to: Register.self)(ptr, callback)
        unsafeBitCast(pStart, to: Start.self)(ptr, 0)
    }
}

// Saved settings from the menu bar.
edgeWidth = Pref.float("zoneSize", default: edgeWidth)
bottomHeight = edgeWidth + 0.04
stepDistance = Pref.float("slideStep", default: stepDistance)
trackpadOn = Pref.bool("trackpadOn", default: true)
tilingOn = Pref.bool("tilingOn", default: true)
edges = Edges.saved()
bigSpotFollows = Pref.bool("bigSpotFollows", default: true)

let trusted = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
if !trusted { print("Accessibility permission missing: allow it in System Settings > Privacy & Security > Accessibility") }

let app = NSApplication.shared
app.setActivationPolicy(.accessory)  // menu-bar icon only, no Dock icon
// Opening the app while it's already running shows Settings, for when the menu-bar icon is hard to find.
final class Reopen: NSObject, NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { SettingsWindow.show(); return false }
}
let reopen = Reopen()
app.delegate = reopen
MenuBar.shared.install()
Clipboard.shared.start()
Commands.shared.apply()
StayAwake.start()
AutoAwake.shared.start()
AgentGlow.shared.start()
Updater.shared.start()
VolumeMemory.start()
LidBluetooth.start()
MicLight.start()
HoldToQuit.start()
#if DEV
Dev.start()
#endif
if #available(macOS 14.2, *) { AppAudio.shared.start() }
if trusted {
    startTrackpadAndKeys()
} else {
    Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { t in
        if AXIsProcessTrusted() { t.invalidate(); startTrackpadAndKeys() }
    }
}
SetupWindow.showIfNeeded()
app.run()
