import Foundation

// Instant Dock popup: wherever the Dock is hidden (in full-screen apps, or with auto-hide on), it appears as soon
// as the pointer reaches the edge (macOS waits about half a second) and slides in quickly. Your own Dock settings,
// auto-hide included, are left as they are. The Dock restarts for a moment when this is switched.
enum DockPopup {
    static var enabled = Pref.bool("dockPopup", default: false) {
        didSet { guard enabled != oldValue else { return }; Pref.set(enabled, "dockPopup"); apply() }
    }

    private static func defaults(_ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        p.arguments = args
        try? p.run(); p.waitUntilExit()
    }

    private static func apply() {
        if enabled {
            defaults(["write", "com.apple.dock", "autohide-delay", "-float", "0"])
            defaults(["write", "com.apple.dock", "autohide-time-modifier", "-float", "0.25"])
        } else {
            defaults(["delete", "com.apple.dock", "autohide-delay"])
            defaults(["delete", "com.apple.dock", "autohide-time-modifier"])
        }
        let k = Process()
        k.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        k.arguments = ["Dock"]  // the Dock reads these settings when it starts; macOS restarts it at once
        try? k.run()
        print("dock popup: \(enabled ? "instant" : "back to normal")")
    }
}
