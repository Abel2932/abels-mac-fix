import AppKit
import IOKit.hid
import Carbon.HIToolbox

// While the microphone is muted, the Caps Lock light blinks slowly and the screen has a thin red edge.
// The coding-agent glow (yellow or green) takes over the edge while it shows, then the red comes back.
// Only the light changes, never Caps Lock itself. macOS refuses to change the light while a password field is active,
// so the blinking pauses then. Nothing runs while the mic is on: the sound system says when that changes.
enum MicLight {
    static var enabled = Pref.bool("micLight", default: true) {
        didSet { Pref.set(enabled, "micLight"); update() }
    }
    private static var timer: Timer?           // only while muted, or while the light still has to be handed back
    private static var blinking = false, lit = false, failures = 0
    private static var restoring = false
    private static var edge: [NSWindow] = []
    private static var term: DispatchSourceSignal?

    static func start() {
        MicMute.watch { update() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            showEdge(false); update()
        }
        // Hand the light back when the app is stopped, so it never stays lit.
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in handBack() }
        signal(SIGTERM, SIG_IGN)
        term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        term?.setEventHandler { handBack(); signal(SIGTERM, SIG_DFL); raise(SIGTERM) }
        term?.resume()
        restoring = Pref.bool("micLightHeld", default: false)   // the last run ended before it could hand the light back
        update()
    }

    private static func update() {
        tick()
        let needed = blinking || restoring
        if needed, timer == nil {
            let t = Timer(timeInterval: 0.8, repeats: true) { _ in update() }
            RunLoop.main.add(t, forMode: .common)  // keeps blinking while a menu is open
            timer = t
        } else if !needed, timer != nil {
            timer?.invalidate(); timer = nil
            print("mic light: idle")
        }
    }

    private static func tick() {
        let muted = enabled && MicMute.isMuted()
        showEdge(muted && AgentGlow.shared.state == .off)
        guard muted else { handBack(); return }
        if !blinking {
            blinking = true; restoring = false; lit = false; failures = 0
            findLights()
            if !lights.isEmpty { Pref.set(true, "micLightHeld") }
            print("mic light: muted")
        }
        lit.toggle()
        if setLights(lit) { failures = 0; return }
        failures += 1
        if failures % 10 == 1 { findLights() }  // a keyboard was unplugged or connected
        if !lights.isEmpty { Pref.set(true, "micLightHeld") }
    }

    // Gives the light back to Caps Lock. During a password field macOS refuses, so the timer tries again afterwards.
    private static func handBack() {
        if blinking { blinking = false; restoring = true; failures = 0 }
        guard restoring else { return }
        if lights.isEmpty || failures % 10 == 1 { findLights() }
        let capsOn = CGEventSource.flagsState(.combinedSessionState).contains(.maskAlphaShift)
        if !lights.isEmpty, !setLights(capsOn), IsSecureEventInputEnabled() || failures < 10 { failures += 1; return }
        restoring = false
        Pref.set(false, "micLightHeld")
        closeLights()
    }

    // ---- the thin red edge ----
    private static func showEdge(_ on: Bool) {
        guard on == edge.isEmpty else { return }
        if on { edge = AgentGlow.edges(NSColor(srgbRed: 1, green: 0.12, blue: 0.1, alpha: 1), pulse: false, reach: 0.4) }
        else { edge.forEach { $0.orderOut(nil) }; edge = [] }
    }

    // ---- the Caps Lock light of every keyboard that has one ----
    private static let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    private static var lights: [(IOHIDDevice, IOHIDElement)] = []
    private static var logged = ""

    private static func closeLights() {
        for (d, _) in lights { IOHIDDeviceClose(d, 0) }
        lights = []
    }
    private static func findLights() {
        closeLights()
        var found = "no Input Monitoring permission, so only the red edge"
        // Checked first, so this never brings up the permission question by itself.
        if IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted {
            IOHIDManagerSetDeviceMatching(manager, [kIOHIDDeviceUsagePageKey: 1, kIOHIDDeviceUsageKey: 6] as CFDictionary)
            for d in (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? [] where IOHIDDeviceOpen(d, 0) == kIOReturnSuccess {
                let all = (IOHIDDeviceCopyMatchingElements(d, nil, 0) as? [IOHIDElement]) ?? []
                if let e = all.first(where: { IOHIDElementGetUsagePage($0) == 8 && IOHIDElementGetUsage($0) == 2 }) { lights.append((d, e)) }
                else { IOHIDDeviceClose(d, 0) }
            }
            found = "\(lights.count) keyboard\(lights.count == 1 ? "" : "s") with a Caps Lock light"
        }
        if found != logged { logged = found; print("mic light: \(found)") }
    }
    private static func setLights(_ on: Bool) -> Bool {
        var ok = !lights.isEmpty
        for (d, e) in lights {
            if IOHIDDeviceSetValue(d, e, IOHIDValueCreateWithIntegerValue(kCFAllocatorDefault, e, 0, on ? 1 : 0)) != kIOReturnSuccess { ok = false }
        }
        return ok
    }
}
