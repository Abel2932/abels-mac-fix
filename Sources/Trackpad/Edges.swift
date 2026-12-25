import AppKit

// What sliding along one edge of the trackpad changes.
enum EdgeAction: String, CaseIterable {
    case brightness, volume, keyboardLight, skip, off

    // Key codes for sliding up (or right) and down (or left); -1 does nothing.
    var keys: (up: Int32, down: Int32) {
        switch self {
        case .brightness: (BRIGHTNESS_UP, BRIGHTNESS_DOWN)
        case .volume: (SOUND_UP, SOUND_DOWN)
        case .keyboardLight: (ILLUMINATION_UP, ILLUMINATION_DOWN)
        case .skip: (SEEK_FORWARD, SEEK_BACK)
        case .off: (-1, -1)
        }
    }
    var title: String {
        switch self {
        case .brightness: "Brightness"
        case .volume: "Volume"
        case .keyboardLight: "Keyboard light"
        case .skip: "Skip back / forward"
        case .off: "Nothing"
        }
    }
    var symbol: String? {
        switch self {
        case .brightness: "sun.max.fill"
        case .volume: "speaker.wave.2.fill"
        case .keyboardLight: "light.max"
        case .skip: "forward.fill"
        case .off: nil
        }
    }
    var color: NSColor {
        switch self {
        case .brightness: .systemOrange
        case .volume: .systemBlue
        case .keyboardLight: .systemPurple
        case .skip: .systemGreen
        case .off: .secondaryLabelColor.withAlphaComponent(0.3)
        }
    }
}

// Plain values only: the trackpad's own thread reads this while the settings change it.
struct Edges {
    var left = EdgeAction.brightness, right = EdgeAction.volume, bottom = EdgeAction.keyboardLight, top = EdgeAction.skip

    subscript(zone: Zone) -> EdgeAction {
        get { switch zone { case .left: left; case .right: right; case .bottom: bottom; case .top: top; case .none: .off } }
        set { switch zone { case .left: left = newValue; case .right: right = newValue; case .bottom: bottom = newValue; case .top: top = newValue; case .none: break } }
    }

    static func saved() -> Edges {
        var e = Edges()
        for (zone, name) in Pref.d.dictionary(forKey: "edges") as? [String: String] ?? [:] {
            if let z = Zone(rawValue: zone), let a = EdgeAction(rawValue: name) { e[z] = a }
        }
        return e
    }
    func save() {
        Pref.set(Dictionary(uniqueKeysWithValues: [Zone.left, .right, .bottom, .top].map { ($0.rawValue, self[$0].rawValue) }), "edges")
    }
}
var edges = Edges()
