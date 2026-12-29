import AppKit
import CoreAudio
import AudioToolbox

// Right Option + M mutes and unmutes all of the Mac's microphones, for every app.
// On unless switched off in Settings. Like OneHandTiling it uses an event tap that can drop events, so the M
// doesn't also type µ; it drops only that one combination and only exists while the switch is on.
enum MicMute {
    static var enabled = Pref.bool("micMute", default: true) {
        didSet { Pref.set(enabled, "micMute"); if !enabled, isMuted() { _ = setMuted(false) }; apply() }
    }
    private static var tap: CFMachPort?
    private static var source: CFRunLoopSource?
    private static var swallowed = false
    private static var retry: Timer?

    static func apply() {
        retry?.invalidate(); retry = nil
        if enabled, tap == nil {
            if AXIsProcessTrusted() { start() }
            if tap == nil { retry = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { _ in apply() } }
        }
        if !enabled, let t = tap {
            CGEvent.tapEnable(tap: t, enable: false)
            if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
            CFMachPortInvalidate(t)
            tap = nil; source = nil; swallowed = false
        }
    }

    private static func start() {
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.keyUp.rawValue)
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: callback, userInfo: nil) else { return }
        tap = t
        source = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
    }

    private static let callback: CGEventTapCallBack = { _, type, event, _ in
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard event.getIntegerValueField(.keyboardEventKeycode) == 46 else { return Unmanaged.passUnretained(event) }
        if type == .keyUp {
            defer { swallowed = false }
            return swallowed ? nil : Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
            return swallowed ? nil : Unmanaged.passUnretained(event)
        }
        let raw = event.flags.rawValue
        guard raw & 0x40 != 0, raw & 0x20 == 0,
              event.flags.intersection([.maskCommand, .maskControl, .maskShift]).isEmpty else { return Unmanaged.passUnretained(event) }
        swallowed = true
        DispatchQueue.main.async(execute: toggle)
        return nil
    }

    // Also used by Quick Actions, whether or not the Right Option + M switch is on.
    static func toggle() {
        let want = !isMuted()
        let ok = setMuted(want)
        print("mic: \(want ? "mute" : "unmute") \(ok ? "ok" : "failed")")
        HUD.show(ok ? (want ? "Mic muted" : "Mic on") : "This mic can't be muted", red: want || !ok)
        MenuBar.shared.refreshIcon()
    }

    // Every connected input device that can be muted, not just the default one: a call app can record from a
    // different mic than the system default (e.g. the built-in mic while headphones are the default).
    private static var muteAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
        mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)

    // Calls back on the main thread when a mic is muted or unmuted, by any app, or when one is connected or removed.
    static func watch(_ changed: @escaping () -> Void) {
        var watched: Set<AudioObjectID> = []
        func watchMics() {
            let now = Set(mics())
            for id in now.subtracting(watched) {
                AudioObjectAddPropertyListenerBlock(id, &muteAddr, .main) { _, _ in changed() }
            }
            watched = now
        }
        var devices = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devices, .main) { _, _ in watchMics(); changed() }
        watchMics()
    }

    private static func mics() -> [AudioObjectID] {
        let sys = AudioObjectID(kAudioObjectSystemObject)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / 4)
        guard AudioObjectGetPropertyData(sys, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.filter { id in
            var settable: DarwinBoolean = false
            return AudioObjectHasProperty(id, &muteAddr)
                && AudioObjectIsPropertySettable(id, &muteAddr, &settable) == noErr && settable.boolValue
        }
    }

    private static func isMuted(_ id: AudioObjectID) -> Bool {
        var v: UInt32 = 0; var size = UInt32(4)
        return AudioObjectGetPropertyData(id, &muteAddr, 0, nil, &size, &v) == noErr && v != 0
    }
    static func isMuted() -> Bool {
        let all = mics()
        return !all.isEmpty && all.allSatisfy { isMuted($0) }
    }
    static func setMuted(_ muted: Bool) -> Bool {
        let all = mics()
        var ok = !all.isEmpty
        for id in all {
            var v: UInt32 = muted ? 1 : 0
            if AudioObjectSetPropertyData(id, &muteAddr, 0, nil, 4, &v) != noErr || isMuted(id) != muted { ok = false }
        }
        return ok
    }
}
