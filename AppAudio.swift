import AppKit
import AudioToolbox
import CoreAudio

// Per-app volume and output device, using Core Audio process taps (macOS 14.2+).
// An app left at 100% on the system default output isn't touched. Otherwise its audio is tapped (which mutes
// it at the source), scaled, and played on the chosen device through a private aggregate device. Taps belong to
// this process, so if Abel's Mac Fix quits or crashes every app's sound goes straight back to normal.

struct AudioApp { let key: String; let name: String; let icon: NSImage?; var playing = false }
struct OutputDevice { let uid: String; let name: String }

private func address(_ selector: AudioObjectPropertySelector,
                     _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

private func value<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ fallback: T) -> T {
    var a = address(selector)
    var v = fallback
    var size = UInt32(MemoryLayout<T>.size)
    return AudioObjectGetPropertyData(object, &a, 0, nil, &size, &v) == noErr ? v : fallback
}

private func value<T>(_ object: AudioObjectID, _ addr: AudioObjectPropertyAddress, _ fallback: T) -> T {
    var a = addr
    var v = fallback
    var size = UInt32(MemoryLayout<T>.size)
    return AudioObjectGetPropertyData(object, &a, 0, nil, &size, &v) == noErr ? v : fallback
}

private func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var a = address(selector)
    var ref: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(object, &a, 0, nil, &size, &ref) == noErr, let s = ref?.takeRetainedValue() else { return nil }
    return s as String
}

private func ids(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                 _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
    var a = address(selector, scope)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(object, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
    var list = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    return AudioObjectGetPropertyData(object, &a, 0, nil, &size, &list) == noErr ? list : []
}

// Copies the last `sourceChannels` input channels (the tap: an aggregate device lists it after the output
// device's own inputs) to every output channel, wrapping around, scaled by `gain`. Runs on the audio thread,
// so it allocates nothing.
func mixTap(_ input: UnsafePointer<AudioBufferList>, into output: UnsafeMutablePointer<AudioBufferList>,
            gain: Float, sourceChannels: Int = 2) {
    let ins = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
    let outs = UnsafeMutableAudioBufferListPointer(output)
    var totalIn = 0
    for b in ins { totalIn += Int(b.mNumberChannels) }
    let src = min(sourceChannels, totalIn)
    var outBase = 0
    for ob in outs {
        let oc = max(Int(ob.mNumberChannels), 1)
        defer { outBase += oc }
        guard let od = ob.mData else { continue }
        let o = od.assumingMemoryBound(to: Float.self)
        let frames = Int(ob.mDataByteSize) / 4 / oc
        for c in 0..<oc {
            var copied = 0
            if src > 0 {
                var want = totalIn - src + (outBase + c) % src  // channel index across all input buffers
                for ib in ins {
                    let ic = Int(ib.mNumberChannels)
                    if want < ic {
                        if let idata = ib.mData, ic > 0 {
                            let s = idata.assumingMemoryBound(to: Float.self)
                            copied = min(frames, Int(ib.mDataByteSize) / 4 / ic)
                            for f in 0..<copied { o[f * oc + c] = s[f * ic + want] * gain }
                        }
                        break
                    }
                    want -= ic
                }
            }
            for f in copied..<frames { o[f * oc + c] = 0 }
        }
    }
}

@available(macOS 14.2, *)
final class AppAudio {
    static let shared = AppAudio()

    private final class Route {
        var tap = AudioObjectID(kAudioObjectUnknown)
        var aggregate = AudioObjectID(kAudioObjectUnknown)
        var proc: AudioDeviceIOProcID?
        let gain = UnsafeMutablePointer<Float>.allocate(capacity: 1)  // read by the audio thread
        let stats = UnsafeMutablePointer<Float>.allocate(capacity: 3)  // audio thread writes: callbacks, input peak, input channels
        let deviceUID: String
        init(deviceUID: String, gain: Float) {
            self.deviceUID = deviceUID; self.gain.pointee = gain
            stats.initialize(repeating: 0, count: 3)
        }
        deinit { gain.deallocate(); stats.deallocate() }
    }
    private var routes: [AudioObjectID: Route] = [:]  // by Core Audio process object

    func start() {
        for selector in [kAudioHardwarePropertyProcessObjectList, kAudioHardwarePropertyDefaultOutputDevice,
                         kAudioHardwarePropertyDevices] {
            var a = address(selector)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main) { [weak self] _, _ in
                self?.reconcile()
            }
        }
        reconcile()
    }

    // ---- saved settings, per app ----
    func volume(_ key: String) -> Float { (Pref.d.dictionary(forKey: "audio:" + key)?["volume"] as? Float) ?? 1 }
    func device(_ key: String) -> String? { Pref.d.dictionary(forKey: "audio:" + key)?["device"] as? String }
    func setVolume(_ v: Float, for key: String) { save(key, volume: v, device: device(key)) }

    // While a slider is being dragged: change the live volume without saving every step.
    func previewVolume(_ v: Float, for key: String) {
        let live = routes.filter { owner($0.key).key == key }
        if live.isEmpty { setVolume(v, for: key) } else { live.values.forEach { $0.gain.pointee = v } }
    }
    func setDevice(_ uid: String?, for key: String) { save(key, volume: volume(key), device: uid) }

    // ---- one volume for every output ----
    // macOS keeps a separate volume for every output and the volume keys only change the current one, so an app
    // sent to another output (e.g. the speakers while headphones are on) could be muted, at 0% or far too loud.
    // Instead, every output an app is sent to follows the system volume and mute: one slider for all of them.
    private var watchedDevice = AudioObjectID(kAudioObjectUnknown)
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private static let watched = [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute]

    private func defaultDeviceID() -> AudioObjectID {
        value(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0))
    }

    // Follows volume and mute changes on whichever output is the system's current one.
    private func watchSystemVolume() {
        let current = defaultDeviceID()
        guard current != watchedDevice else { return }
        if let old = volumeListener, watchedDevice != kAudioObjectUnknown {
            for sel in Self.watched {
                var a = address(sel, kAudioObjectPropertyScopeOutput)
                AudioObjectRemovePropertyListenerBlock(watchedDevice, &a, .main, old)
            }
        }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.syncOutputs() }
        for sel in Self.watched {
            var a = address(sel, kAudioObjectPropertyScopeOutput)
            AudioObjectAddPropertyListenerBlock(current, &a, .main, block)
        }
        watchedDevice = current
        volumeListener = block
    }

    var systemVolume: Float {
        value(defaultDeviceID(), address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput), Float32(1))
    }

    func setSystemVolume(_ v: Float) {
        setOutput(defaultDeviceID(), volume: v, muted: v < 0.01 ? true : false)  // the listener syncs the rest
    }

    var onSystemVolumeChange: ((Float) -> Void)?  // keeps a slider in the open menu in step

    private func syncOutputs() {
        let current = defaultDeviceID()
        let level = systemVolume
        onSystemVolumeChange?(level)
        let muted = value(current, address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput), UInt32(0)) != 0
        for uid in Set(routes.values.map(\.deviceUID)) {
            if let id = deviceID(uid), id != current { setOutput(id, volume: level, muted: muted) }
        }
    }

    private func setOutput(_ id: AudioObjectID, volume: Float, muted: Bool) {
        var volAddr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)
        var level = Float32(min(max(volume, 0), 1))
        AudioObjectSetPropertyData(id, &volAddr, 0, nil, UInt32(MemoryLayout<Float32>.size), &level)
        var muteAddr = address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)
        var m: UInt32 = muted ? 1 : 0
        AudioObjectSetPropertyData(id, &muteAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
    }

    private func deviceID(_ uid: String) -> AudioObjectID? {
        ids(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices)
            .first { string($0, kAudioDevicePropertyDeviceUID) == uid }
    }

    private func save(_ key: String, volume: Float, device: String?) {
        if volume >= 0.999 && device == nil {
            Pref.d.removeObject(forKey: "audio:" + key)
        } else {
            var d: [String: Any] = ["volume": volume]
            if let device { d["device"] = device }
            Pref.d.set(d, forKey: "audio:" + key)
        }
        reconcile()
    }

    // ---- what's playing ----
    private func processObjects() -> [AudioObjectID] {
        ids(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList)
            .filter { value($0, kAudioProcessPropertyPID, pid_t(-1)) != getpid() }
    }

    // Groups a process under its app, so helper processes (a browser's, an Electron app's) share one slider.
    private func owner(_ object: AudioObjectID) -> (key: String, app: NSRunningApplication?) {
        let pid = value(object, kAudioProcessPropertyPID, pid_t(-1))
        let bundle = string(object, kAudioProcessPropertyBundleID) ?? ""
        if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
           let id = app.bundleIdentifier { return (id, app) }
        // shortcut: helpers are matched to their app by bundle-ID prefix (com.google.Chrome.helper → Chrome);
        // Safari's web audio comes from a shared WebKit process and shows up under its own name.
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if let id = app.bundleIdentifier, bundle.hasPrefix(id + ".") { return (id, app) }
        }
        if !bundle.isEmpty { return (bundle, nil) }
        var path = [CChar](repeating: 0, count: 4096)
        proc_pidpath(pid, &path, UInt32(path.count))
        let name = (String(cString: path) as NSString).lastPathComponent
        return (name.isEmpty ? "pid \(pid)" : name, nil)
    }

    private func displayName(_ key: String) -> String {
        if key.hasPrefix("com.apple.WebKit") { return "Safari & Web Pages" }
        return key.split(separator: ".").last.map(String.init) ?? key
    }

    // Apps playing sound now, plus any app with a saved setting that's running.
    func apps() -> [AudioApp] {
        var found: [String: (app: AudioApp, playing: Bool)] = [:]
        for object in processObjects() {
            let (key, app) = owner(object)
            let playing = value(object, kAudioProcessPropertyIsRunningOutput, UInt32(0)) != 0
            let entry = found[key] ?? (AudioApp(key: key, name: app?.localizedName ?? displayName(key), icon: app?.icon), false)
            found[key] = (entry.app, entry.playing || playing)
        }
        return found.values
            .filter { $0.playing || Pref.d.dictionary(forKey: "audio:" + $0.app.key) != nil }
            .map { var app = $0.app; app.playing = $0.playing; return app }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func outputDevices() -> [OutputDevice] {
        ids(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices).compactMap { id in
            guard !ids(id, kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput).isEmpty,
                  let uid = string(id, kAudioDevicePropertyDeviceUID), !uid.hasPrefix("trackpadzones."),
                  let name = string(id, kAudioObjectPropertyName) else { return nil }
            return OutputDevice(uid: uid, name: name)
        }
    }

    private func defaultOutputUID() -> String {
        let id = value(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0))
        return string(id, kAudioDevicePropertyDeviceUID) ?? ""
    }

    // ---- routing ----
    // Makes the live routes match the saved settings. Cheap when nothing is customised.
    func reconcile() {
        watchSystemVolume()
        defer { syncOutputs() }
        let defaultUID = defaultOutputUID()
        let available = Set(outputDevices().map(\.uid))
        var wanted: [AudioObjectID: (gain: Float, uid: String)] = [:]
        for object in processObjects() {
            let key = owner(object).key
            guard Pref.d.dictionary(forKey: "audio:" + key) != nil else { continue }
            let chosen = device(key).flatMap { available.contains($0) ? $0 : nil }
            let uid = chosen ?? defaultUID
            if volume(key) < 0.999 || uid != defaultUID { wanted[object] = (volume(key), uid) }
        }
        for (object, route) in routes {
            if let w = wanted[object], w.uid == route.deviceUID { continue }
            destroy(route)
            routes[object] = nil
        }
        for (object, w) in wanted {
            if let route = routes[object] {
                route.gain.pointee = w.gain
            } else if let route = makeRoute(object, deviceUID: w.uid, gain: w.gain) {
                routes[object] = route
            }
        }
    }

    private func makeRoute(_ process: AudioObjectID, deviceUID: String, gain: Float) -> Route? {
        let route = Route(deviceUID: deviceUID, gain: gain)
        let tap = CATapDescription(stereoMixdownOfProcesses: [process])
        tap.uuid = UUID()
        tap.muteBehavior = .mutedWhenTapped
        tap.isPrivate = true
        var err = AudioHardwareCreateProcessTap(tap, &route.tap)
        guard err == noErr else { print("audio: tap failed (\(err))"); return nil }

        let config: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Abel's Mac Fix",
            kAudioAggregateDeviceUIDKey: "trackpadzones." + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: deviceUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: deviceUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapUIDKey: tap.uuid.uuidString]],
        ]
        err = AudioHardwareCreateAggregateDevice(config as CFDictionary, &route.aggregate)
        guard err == noErr else { print("audio: aggregate failed (\(err))"); destroy(route); return nil }

        let gainPtr = route.gain, stats = route.stats
        err = AudioDeviceCreateIOProcIDWithBlock(&route.proc, route.aggregate, nil) { _, input, _, output, _ in
            mixTap(input, into: output, gain: gainPtr.pointee)
            stats[0] += 1
            let ins = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            var channels = 0
            for b in ins {
                channels += Int(b.mNumberChannels)
                guard let d = b.mData else { continue }
                let f = d.assumingMemoryBound(to: Float.self)
                for i in 0..<Int(b.mDataByteSize) / 4 { stats[1] = max(stats[1], abs(f[i])) }
            }
            stats[2] = Float(channels)
        }
        guard err == noErr else { print("audio: IO failed (\(err))"); destroy(route); return nil }
        err = AudioDeviceStart(route.aggregate, route.proc)
        guard err == noErr else { print("audio: start failed (\(err))"); destroy(route); return nil }
        print("audio: routing process \(process) to \(deviceUID) at \(Int(gain * 100))%")
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak route] in  // one health report for the log
            guard let route else { return }
            print("audio: route check: \(Int(route.stats[0])) callbacks, \(Int(route.stats[2])) input channels, input peak \(route.stats[1])")
        }
        return route
    }

    private func destroy(_ route: Route) {
        if let proc = route.proc {
            AudioDeviceStop(route.aggregate, proc)
            AudioDeviceDestroyIOProcID(route.aggregate, proc)
        }
        if route.aggregate != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(route.aggregate) }
        if route.tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(route.tap) }
    }
}
