import AppKit
import Carbon.HIToolbox

// Global keyboard shortcuts through the system hotkey service. Needs no permission: macOS only tells the app
// about the exact key combinations registered here, never about other typing.
enum HotKeys {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var refs: [UInt32: EventHotKeyRef] = [:]
    private static var nextID: UInt32 = 1
    private static var installed = false

    // Returns an id for `unregister`, or nil if another app already uses the combination.
    @discardableResult
    static func register(_ keyCode: Int, _ modifiers: Int, _ action: @escaping () -> Void) -> UInt32? {
        installHandler()
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let err = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), EventHotKeyID(signature: OSType(0x414D4658), id: id),
                                      GetApplicationEventTarget(), 0, &ref)  // signature 'AMFX'
        guard err == noErr, let ref else { return nil }
        refs[id] = ref
        actions[id] = action
        return id
    }

    static func unregister(_ id: UInt32) {
        if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        actions[id] = nil
    }

    private static func installHandler() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            let err = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard err == noErr, hk.signature == OSType(0x414D4658), let action = HotKeys.actions[hk.id] else {
                return OSStatus(eventNotHandledErr)
            }
            DispatchQueue.main.async { action() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
