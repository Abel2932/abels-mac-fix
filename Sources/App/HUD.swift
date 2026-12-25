import AppKit

// A short message in a dark pill near the bottom of the screen, gone after a moment.
enum HUD {
    private static var panel: NSPanel?
    private static var hide: Timer?

    static func show(_ text: String, red: Bool = false) {
        panel?.orderOut(nil); hide?.invalidate()
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 17, weight: .semibold)
        label.textColor = .white
        label.sizeToFit()
        let size = NSSize(width: label.frame.width + 48, height: 44)
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar; p.isOpaque = false; p.backgroundColor = .clear; p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; p.isReleasedWhenClosed = false
        let v = NSView(frame: NSRect(origin: .zero, size: size))
        v.wantsLayer = true
        v.layer?.cornerRadius = 22
        v.layer?.backgroundColor = (red ? NSColor.systemRed : NSColor(white: 0.12, alpha: 0.92)).cgColor
        label.setFrameOrigin(NSPoint(x: 24, y: (44 - label.frame.height) / 2))
        v.addSubview(label); p.contentView = v
        if let s = NSScreen.main {
            p.setFrameOrigin(NSPoint(x: s.frame.midX - size.width / 2, y: s.visibleFrame.minY + 90))
        }
        p.orderFrontRegardless(); panel = p
        hide = Timer.scheduledTimer(withTimeInterval: 1.4, repeats: false) { _ in p.orderOut(nil) }
    }
}
