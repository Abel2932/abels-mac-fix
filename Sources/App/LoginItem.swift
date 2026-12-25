import Foundation
import ServiceManagement

// Opening at login. Turned on the first time the app runs; after that it's the person's own choice in Settings.
enum LoginItem {
    static var isApp: Bool { Bundle.main.bundleURL.pathExtension == "app" }
    static var on: Bool {
        get { isApp && SMAppService.mainApp.status == .enabled }
        set {
            do { if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
            catch { print("login item: \(error.localizedDescription)"); HUD.show("Couldn't change Login Items", red: true) }
        }
    }
    static func firstRun() {
        guard isApp, !Pref.bool("loginItemSet", default: false) else { return }
        do { try SMAppService.mainApp.register(); Pref.set(true, "loginItemSet") } catch { print("Could not add to Login Items: \(error)") }
    }
}
