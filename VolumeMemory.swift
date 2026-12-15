import AudioToolbox
import CoreAudio
import Foundation

// Remembers the volume of each output. macOS keeps one volume per device in theory, but switching from speakers to
// headphones often lands at whatever level was last used, sometimes far too loud. This saves the level whenever it
// changes on the current output, and puts the saved level back when that output becomes the default again.
enum VolumeMemory {
    static var enabled = Pref.bool("rememberVolume", default: true) { didSet { Pref.set(enabled, "rememberVolume") } }
    private static var device = AudioObjectID(0)
    private static var saved: [String: Double] = (Pref.d.dictionary(forKey: "outputVolumes") as? [String: Double]) ?? [:]
    private static var restoringUntil = Date.distantPast
    private static let volumeListener: AudioObjectPropertyListenerBlock = { _, _ in volumeChanged() }

    private static func addr(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static var volumeAddr = addr(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)

    static func start() {
        var a = addr(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main) { _, _ in switched() }
        follow(defaultOutput())
    }

    private static func defaultOutput() -> AudioObjectID {
        var a = addr(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr ? id : 0
    }

    private static func uid(_ dev: AudioObjectID) -> String? {
        var a = addr(kAudioDevicePropertyDeviceUID, kAudioObjectPropertyScopeGlobal)
        var ref: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &ref) == noErr, let s = ref?.takeRetainedValue() else { return nil }
        return s as String
    }

    private static func volume(_ dev: AudioObjectID) -> Float32? {
        var v = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(dev, &volumeAddr, 0, nil, &size, &v) == noErr ? v : nil
    }

    // Starts watching the volume of a new default output (and stops watching the old one).
    private static func follow(_ dev: AudioObjectID) {
        if device != 0 { AudioObjectRemovePropertyListenerBlock(device, &volumeAddr, .main, volumeListener) }
        device = dev
        if dev != 0 { AudioObjectAddPropertyListenerBlock(dev, &volumeAddr, .main, volumeListener) }
    }

    private static func switched() {
        let dev = defaultOutput()
        guard dev != device else { return }
        follow(dev)
        guard enabled, dev != 0, let id = uid(dev), let level = saved[id] else { return }
        // macOS sets the new output's own level right after switching; put ours back once that has happened,
        // and don't save the levels it passes through meanwhile.
        restoringUntil = Date().addingTimeInterval(0.8)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            guard device == dev else { return }
            var settable = DarwinBoolean(false)
            guard AudioObjectIsPropertySettable(dev, &volumeAddr, &settable) == noErr, settable.boolValue else { return }
            var v = Float32(level)
            AudioObjectSetPropertyData(dev, &volumeAddr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        }
    }

    private static func volumeChanged() {
        guard enabled, Date() > restoringUntil, device != 0, let id = uid(device), let v = volume(device) else { return }
        saved[id] = Double(v)
        Pref.set(saved, "outputVolumes")
    }
}
