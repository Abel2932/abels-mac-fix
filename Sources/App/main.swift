// Hold Option and slide one finger on the trackpad:
//   left edge up/down   -> screen brightness
//   right edge up/down  -> volume
//   bottom middle L/R   -> keyboard backlight
//   top middle L/R      -> skip back / forward in the playing video or song
// Reads raw touches from Apple's private MultitouchSupport framework and sends
// the same media-key events the F-keys send, so the normal on-screen HUD appears.
import AppKit
import AudioToolbox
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

enum Zone { case left, right, bottom, top, none }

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

    var upKey: Int32 {
        switch zone { case .left: BRIGHTNESS_UP; case .right: SOUND_UP; case .bottom: ILLUMINATION_UP; case .top: SEEK_FORWARD; case .none: -1 }
    }
    var downKey: Int32 {
        switch zone { case .left: BRIGHTNESS_DOWN; case .right: SOUND_DOWN; case .bottom: ILLUMINATION_DOWN; case .top: SEEK_BACK; case .none: -1 }
    }
}

func pressMediaKey(_ key: Int32) {
    guard key >= 0 else { return }
    if key == SEEK_FORWARD || key == SEEK_BACK { Media.skip(forward: key == SEEK_FORWARD); return }
    for down in [true, false] {
        let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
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

// Usable screen area (below the menu bar, above the Dock) in Accessibility coordinates.
func tileArea() -> CGRect {
    let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
    let vf = NSScreen.main?.visibleFrame ?? .zero
    return CGRect(x: vf.minX, y: primaryHeight - vf.maxY, width: vf.width, height: vf.height)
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

func applyTiles() {
    for (s, cell) in zip(savedFrames, gridLayout(count: savedFrames.count, area: tileArea())) { setFrame(s.window, cell) }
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
        for s in savedFrames { setFrame(s.window, s.frame) }
        savedFrames = []; tiled = false
    } else {
        savedFrames = movableWindows().compactMap { w in frameOf(w).map { (window: w, frame: $0) } }
        focusedLast()
        applyTiles()
        tiled = true
    }
    updateFocusTimer()
}

var rightShiftHeld = false
var keyTap: CFMachPort?
let keyCallback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout { CGEvent.tapEnable(tap: keyTap!, enable: true); return nil }
    // Right Shift is keycode 60. Each flagsChanged event is either its press or its release.
    if type == .flagsChanged, event.getIntegerValueField(.keyboardEventKeycode) == 60 {
        rightShiftHeld.toggle()
        if rightShiftHeld, tilingOn, event.flags.contains(.maskAlternate) { DispatchQueue.main.async { toggleTiling() } }
    }
    return Unmanaged.passUnretained(event)
}

// ---- self-check: `trackpad-zones --test` (abels-mac-fix in the app) ----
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
    // Updates: only "v<number>.<number>.<number>" tags count, newer means a higher number, and a zip whose
    // signature doesn't check out is refused.
    assert(Updater.version(fromTag: "v1.2.10") == "1.2.10")
    assert(Updater.version(fromTag: "v1.2") == nil && Updater.version(fromTag: "1.2.3") == nil && Updater.version(fromTag: "v1.2.3-beta") == nil)
    assert(Updater.isNewer("1.2.10", than: "1.2.9") && Updater.isNewer("2.0.0", than: "1.9.9"))
    assert(!Updater.isNewer("1.2.2", than: "1.2.2") && !Updater.isNewer("1.2.1", than: "1.2.2"))
    assert(!Updater.verify(zip: Data("zip".utf8), signature: Data(repeating: 1, count: 64), version: "9.9.9"))
    // screen glow: which agent messages need you, and red beats yellow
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
    do { try SMAppService.mainApp.register() } catch { print("Could not add to Login Items: \(error)") }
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
    if !keys.isEmpty { DispatchQueue.main.async { keys.forEach(pressMediaKey) } }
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
    WindowSnap.apply()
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
bigSpotFollows = Pref.bool("bigSpotFollows", default: true)

let trusted = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
if !trusted { print("Accessibility permission missing: allow it in System Settings > Privacy & Security > Accessibility") }

let app = NSApplication.shared
app.setActivationPolicy(.accessory)  // menu-bar icon only, no Dock icon
MenuBar.shared.install()
Clipboard.shared.start()
ClipboardWindow.registerShortcut()
StayAwake.start()
AutoAwake.shared.start()
AgentGlow.shared.start()
Updater.shared.start()
VolumeMemory.start()
LidBluetooth.start()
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
app.run()
