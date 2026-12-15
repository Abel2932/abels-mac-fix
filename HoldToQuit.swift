import AppKit
import Carbon.HIToolbox
import QuartzCore

// Hold Command + Q to quit: a quick press does nothing, so reaching for Command + W can't close the whole app.
// While the keys are held, a small panel fills up; after half a second the app in front gets its own Command + Q.
// Uses the system hotkey service, so it needs no extra permission. Off by default; switched on in Settings.
enum HoldToQuit {
    static var enabled = Pref.bool("holdToQuit", default: false) { didSet { Pref.set(enabled, "holdToQuit"); update() } }
    static let holdTime = 0.5
    private static var id: UInt32?
    private static var timer: Timer?
    private static var started = Date.distantPast
    private static var target: NSRunningApplication?
    private static var panel: NSPanel?
    private static let bar = HoldBar(frame: NSRect(x: 0, y: 0, width: 300, height: 76))

    static func start() { update() }

    private static func update() {
        if enabled, id == nil { id = HotKeys.register(kVK_ANSI_Q, cmdKey, pressed) }
        if !enabled, let i = id { HotKeys.unregister(i); id = nil }
    }

    private static func qHeld() -> Bool {
        CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(kVK_ANSI_Q))
            && CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand)
    }

    private static func pressed() {
        guard timer == nil, let app = NSWorkspace.shared.frontmostApplication else { return }
        // Our own app quits the normal way.
        if app.processIdentifier == ProcessInfo.processInfo.processIdentifier { NSApp.terminate(nil); return }
        target = app
        started = Date()
        showPanel()
        bar.run(name: app.localizedName ?? "this app", over: holdTime)
        timer = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { _ in tick() }
    }

    private static func tick() {
        let held = Date().timeIntervalSince(started)
        if !qHeld() { print("hold to quit: let go early, \(target?.localizedName ?? "app") kept open"); finish(); return }
        if held >= holdTime {
            if let app = target, app == NSWorkspace.shared.frontmostApplication { print("hold to quit: quitting \(app.localizedName ?? "app")"); sendQuit(to: app) }
            // Leave the full bar up for a moment so it visibly completes.
            bar.complete()
            timer?.invalidate(); timer = nil; target = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { if timer == nil { panel?.orderOut(nil) } }
        }
    }

    private static func finish() {
        timer?.invalidate(); timer = nil; target = nil
        panel?.orderOut(nil)
    }

    // Sends Command + Q straight to the app, so it quits its own way (asking to save, etc.). Sent to the app
    // directly, it doesn't come back through the hotkey.
    private static func sendQuit(to app: NSRunningApplication) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_Q), keyDown: down) else { continue }
            e.flags = .maskCommand
            e.postToPid(app.processIdentifier)
        }
    }

    private static func showPanel() {
        if panel == nil {
            let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 300, height: 76), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
            p.level = .statusBar
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.contentView = bar
            panel = p
        }
        if let screen = NSScreen.main, let p = panel {
            let f = screen.visibleFrame
            p.setFrameOrigin(NSPoint(x: f.midX - 150, y: f.minY + f.height * 0.18))
        }
        panel?.orderFrontRegardless()
    }
}

// The panel: the app's name and a red bar that fills over the hold time. Core Animation runs the fill on its own,
// so it stays smooth whatever the main thread is doing.
final class HoldBar: NSVisualEffectView {
    private let label = NSTextField(labelWithString: "")
    private let track = CALayer(), fill = CALayer()
    private let barFrame = CGRect(x: 20, y: 18, width: 260, height: 6)

    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .hudWindow; blendingMode = .behindWindow; state = .active
        wantsLayer = true; layer?.cornerRadius = 14; layer?.masksToBounds = true
        label.font = .systemFont(ofSize: 14, weight: .semibold); label.alignment = .center
        label.frame = NSRect(x: 10, y: 38, width: 280, height: 20); addSubview(label)
        track.frame = barFrame; track.cornerRadius = 3; track.backgroundColor = NSColor.labelColor.withAlphaComponent(0.15).cgColor
        fill.anchorPoint = .zero; fill.frame = CGRect(origin: barFrame.origin, size: CGSize(width: 0, height: 6))
        fill.cornerRadius = 3; fill.backgroundColor = NSColor.systemRed.cgColor
        layer?.addSublayer(track); layer?.addSublayer(fill)
    }
    required init?(coder: NSCoder) { nil }

    func run(name: String, over seconds: Double) {
        label.stringValue = "Hold ⌘Q to quit \(name)"
        fill.removeAllAnimations()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        fill.bounds.size.width = barFrame.width
        CATransaction.commit()
        let a = CABasicAnimation(keyPath: "bounds.size.width")
        a.fromValue = 0; a.toValue = barFrame.width; a.duration = seconds; a.timingFunction = CAMediaTimingFunction(name: .linear)
        fill.add(a, forKey: "fill")
    }

    func complete() { fill.removeAllAnimations() }  // the model width is already full
}

