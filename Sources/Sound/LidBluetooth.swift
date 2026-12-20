import AppKit
import CoreBluetooth
import IOBluetooth
import IOKit

// The Bluetooth on/off switch, as used by macOS's own Bluetooth menu (there is no public call for it).
@_silgen_name("IOBluetoothPreferenceGetControllerPowerState") private func btPowerState() -> Int32
@_silgen_name("IOBluetoothPreferenceSetControllerPowerState") private func btSetPowerState(_ on: Int32)

// Turns Bluetooth off while the lid is closed, so a closed Mac in a bag doesn't grab your headphones from your
// phone. Opening the lid turns it back on, but only if this turned it off. Left alone when an external screen is
// connected (a closed Mac on a desk uses Bluetooth for its keyboard and mouse).
enum LidBluetooth {
    static var enabled = Pref.bool("lidBluetoothOff", default: false) { didSet { Pref.set(enabled, "lidBluetoothOff"); askPermission(); check() } }
    private static var turnedOff = Pref.bool("lidBluetoothTurnedOff", default: false) { didSet { Pref.set(turnedOff, "lidBluetoothTurnedOff") } }
    private static var port: IONotificationPortRef?
    private static var notifier: io_object_t = 0
    private static var central: CBCentralManager?
    private static var lastLog = ""

    // macOS hides the Bluetooth state from apps without Bluetooth permission, and only the public Bluetooth
    // framework asks for it: opening it once shows the "allow Bluetooth" prompt.
    private static func askPermission() {
        guard enabled, central == nil, CBManager.authorization != .allowedAlways else { return }
        central = CBCentralManager(delegate: nil, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    static func start() {
        askPermission()
        // The power manager sends a message whenever the lid opens or closes (and before sleep); re-check on each.
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        if root != 0, let p = IONotificationPortCreate(kIOMainPortDefault) {
            port = p
            IONotificationPortSetDispatchQueue(p, .main)
            IOServiceAddInterestNotification(p, root, kIOGeneralInterest, { _, _, _, _ in
                DispatchQueue.main.async { LidBluetooth.check() }
            }, nil, &notifier)
            IOObjectRelease(root)
        }
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { _ in check() }
        }
        check()
    }

    static var lidClosed: Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(root) }
        guard root != 0, let v = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool else { return false }
        return v
    }

    private static var externalScreen: Bool {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var list = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &list, &count)
        return list.contains { CGDisplayIsBuiltin($0) == 0 }
    }

    static func check() {
        guard enabled || turnedOff else { return }
        let line = "bluetooth: lid \(lidClosed ? "closed" : "open"), \(btPowerState() == 1 ? "on" : "off")\(externalScreen ? ", external screen" : "")"
        if line != lastLog { print(line); lastLog = line }
        if lidClosed {
            guard enabled, !turnedOff, !externalScreen, btPowerState() == 1 else { return }
            btSetPowerState(0)
            turnedOff = true
        } else if turnedOff {
            turnedOff = false
            if btPowerState() == 0 { btSetPowerState(1) }
        }
    }
}
