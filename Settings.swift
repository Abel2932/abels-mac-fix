import Foundation

// Saved settings. The hot paths (trackpad, keys) read plain globals in main.swift; this only stores them.
enum Pref {
    static let d = UserDefaults.standard
    static func bool(_ key: String, default def: Bool) -> Bool { d.object(forKey: key) as? Bool ?? def }
    static func float(_ key: String, default def: Float) -> Float { d.object(forKey: key) as? Float ?? def }
    static func set(_ value: Any?, _ key: String) { d.set(value, forKey: key) }
}
