import AppKit

// A clickable area drawn by hand, with a hover state. The building block of the menu's buttons.
class MenuButton: NSView {
    var onClick: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    private(set) var hovering = false { didSet { if hovering != oldValue { needsDisplay = true; onHover?(hovering) } } }

    init(_ frame: NSRect, label: String) {
        super.init(frame: frame)
        toolTip = label
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(label)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { hovering = false } }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}  // or the click would go on to the menu
    override func mouseUp(with event: NSEvent) { if bounds.contains(convert(event.locationInWindow, from: nil)) { click() } }
    override func accessibilityPerformPress() -> Bool { click(); return true }
    func click() { onClick?() }

    func fill(_ color: NSColor, radius: CGFloat) {
        color.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }
    static func symbol(_ name: String, _ size: CGFloat, _ color: NSColor, weight: NSFont.Weight = .medium) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: weight).applying(.init(paletteColors: [color])))
    }
    static func draw(_ image: NSImage?, centre p: NSPoint) {
        guard let image else { return }
        image.draw(in: NSRect(x: (p.x - image.size.width / 2).rounded(), y: (p.y - image.size.height / 2).rounded(), width: image.size.width, height: image.size.height))
    }
}

// An on/off tile: a symbol over a name, coloured while it's on.
final class Tile: MenuButton {
    private let name: String, symbol: String, onColor: NSColor
    var isOn: Bool { didSet { needsDisplay = true; setAccessibilityValue(isOn) } }

    init(_ frame: NSRect, _ name: String, _ symbol: String, on: Bool, color: NSColor = .controlAccentColor, help: String) {
        self.name = name; self.symbol = symbol; isOn = on; onColor = color
        super.init(frame, label: help)
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel(name)
        setAccessibilityValue(on)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        fill(isOn ? onColor : NSColor.secondaryLabelColor.withAlphaComponent(hovering ? 0.24 : 0.14), radius: 11)
        if isOn, hovering { fill(NSColor.white.withAlphaComponent(0.12), radius: 11) }
        let ink: NSColor = isOn ? .white : .labelColor
        Self.draw(Self.symbol(symbol, 16, ink), centre: NSPoint(x: bounds.midX, y: bounds.midY + 9))
        let style = NSMutableParagraphStyle(); style.alignment = .center; style.lineBreakMode = .byTruncatingTail
        name.draw(in: NSRect(x: 4, y: 7, width: bounds.width - 8, height: 15),
                  withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: ink, .paragraphStyle: style])
    }
}

// A little screen showing where the window will go.
final class PositionButton: MenuButton {
    private let part: CGRect?, symbol: String?   // the part in a 1 x 1 screen with y down, or a symbol instead

    init(_ frame: NSRect, label: String, part: CGRect?, symbol: String? = nil) {
        self.part = part; self.symbol = symbol
        super.init(frame, label: label)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        fill(hovering ? .controlAccentColor : NSColor.secondaryLabelColor.withAlphaComponent(0.14), radius: 7)
        let ink: NSColor = hovering ? .white : .labelColor
        let centre = NSPoint(x: bounds.midX, y: bounds.midY)
        guard let part else { Self.draw(symbol.flatMap { Self.symbol($0, 12, ink) }, centre: centre); return }
        let screen = NSRect(x: centre.x - 10, y: centre.y - 7, width: 20, height: 14)
        let outline = NSBezierPath(roundedRect: screen.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
        ink.withAlphaComponent(0.55).setStroke(); outline.stroke()
        let inner = screen.insetBy(dx: 2, dy: 2)
        ink.setFill()
        NSBezierPath(roundedRect: NSRect(x: inner.minX + part.minX * inner.width, y: inner.maxY - part.maxY * inner.height,
                                         width: part.width * inner.width, height: part.height * inner.height), xRadius: 1, yRadius: 1).fill()
    }
}

// Looks like a search field; opens Quick Actions.
final class SearchPill: MenuButton {
    private let keys: String
    init(_ frame: NSRect, keys: String) { self.keys = keys; super.init(frame, label: "Quick Actions") }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        fill(NSColor.secondaryLabelColor.withAlphaComponent(hovering ? 0.24 : 0.14), radius: bounds.height / 2)
        Self.draw(Self.symbol("magnifyingglass", 12, .secondaryLabelColor), centre: NSPoint(x: 18, y: bounds.midY))
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.secondaryLabelColor]
        let h = "Ag".size(withAttributes: attrs).height, w = keys.size(withAttributes: attrs).width
        "Quick Actions".draw(at: NSPoint(x: 32, y: bounds.midY - h / 2), withAttributes: attrs)
        keys.draw(at: NSPoint(x: bounds.width - 14 - w, y: bounds.midY - h / 2), withAttributes: attrs)
    }
}

// Something that needs attention: an orange strip that says what, and does it when clicked.
final class AlertRow: MenuButton {
    private let text: String, action: String
    init(_ frame: NSRect, _ text: String, _ action: String) { self.text = text; self.action = action; super.init(frame, label: "\(text). \(action)") }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        fill(NSColor.systemOrange.withAlphaComponent(hovering ? 0.32 : 0.2), radius: 9)
        Self.draw(Self.symbol("exclamationmark.triangle.fill", 13, .systemOrange), centre: NSPoint(x: 18, y: bounds.midY))
        let font = NSFont.systemFont(ofSize: 12, weight: .medium), bold = NSFont.systemFont(ofSize: 12, weight: .semibold)
        let h = "Ag".size(withAttributes: [.font: font]).height
        text.draw(at: NSPoint(x: 34, y: bounds.midY - h / 2), withAttributes: [.font: font, .foregroundColor: NSColor.labelColor])
        let a: [NSAttributedString.Key: Any] = [.font: bold, .foregroundColor: NSColor.labelColor]
        action.draw(at: NSPoint(x: bounds.width - 12 - action.size(withAttributes: a).width, y: bounds.midY - h / 2), withAttributes: a)
    }
}

// A small heading; the text on the right can change while the menu is open.
final class HeadingRow: NSView {
    private let right = NSTextField(labelWithString: "")
    init(_ title: String, width: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 24))
        let left = NSTextField(labelWithString: title)
        for (f, color) in [(left, NSColor.secondaryLabelColor), (right, NSColor.labelColor)] {
            f.font = .systemFont(ofSize: 11, weight: .semibold); f.textColor = color
            addSubview(f)
        }
        left.sizeToFit(); left.setFrameOrigin(NSPoint(x: 14, y: 4))
        right.alignment = .right; right.lineBreakMode = .byTruncatingTail
        right.frame = NSRect(x: left.frame.maxX + 8, y: 4, width: width - 14 - left.frame.maxX - 8, height: left.frame.height)
    }
    required init?(coder: NSCoder) { fatalError() }
    var detail: String { get { right.stringValue } set { right.stringValue = newValue } }
}
