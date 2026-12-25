import AppKit
import SwiftUI

// A floating window that takes the keyboard without bringing this app forward, like Spotlight. The app you were
// in stays the active one, so window actions and pasting go to it. It closes when you click elsewhere.
final class KeyPanel: NSPanel {
    var onKey: ((NSEvent) -> Bool)?   // a ⌘ combination; return true if it was used
    override var canBecomeKey: Bool { true }

    static func make(size: NSSize, _ view: some View) -> KeyPanel {
        let p = KeyPanel(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        p.titleVisibility = .hidden; p.titlebarAppearsTransparent = true
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { p.standardWindowButton(b)?.isHidden = true }
        p.level = .floating; p.isReleasedWhenClosed = false; p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        p.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height).ignoresSafeArea())
        p.setContentSize(size)
        return p
    }

    // On the screen with the pointer, a little above the middle.
    func present() {
        let mouse = NSEvent.mouseLocation
        if let s = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main {
            let v = s.visibleFrame
            setFrameOrigin(NSPoint(x: v.midX - frame.width / 2, y: min(v.maxY - frame.height, v.midY - frame.height / 2 + v.height * 0.08)))
        }
        makeKeyAndOrderFront(nil)
    }

    override func resignKey() { super.resignKey(); orderOut(nil) }
    override func cancelOperation(_ sender: Any?) { orderOut(nil) }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if onKey?(event) == true { return true }
        // This app has no Edit menu, so the usual editing keys are passed to the search field by hand.
        if event.modifierFlags.intersection([.command, .option, .control]) == .command {
            let action: Selector? = switch event.charactersIgnoringModifiers {
            case "a": #selector(NSText.selectAll(_:))
            case "c": #selector(NSText.copy(_:))
            case "v": #selector(NSText.paste(_:))
            case "x": #selector(NSText.cut(_:))
            default: nil
            }
            if let action, NSApp.sendAction(action, to: nil, from: self) { return true }
        }
        return super.performKeyEquivalent(with: event)
    }
}

// What a list with a search field needs: the text and which row is selected.
final class ListState: ObservableObject {
    @Published var query = "" { didSet { if query != oldValue { selected = 0 } } }
    @Published var selected = 0
}

// The search field: takes the keyboard at once, and sends the arrow keys and Return to the list.
struct SearchField: NSViewRepresentable {
    let placeholder: String
    @ObservedObject var state: ListState
    let count: () -> Int
    let submit: () -> Void

    // Takes the keyboard as soon as it's in a window (SwiftUI may add it later than it makes it).
    final class Field: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in 
                // Not again if it's already being typed in: that would select the text and the next key replace it.
                if let self, let w = self.window, self.currentEditor() == nil { w.makeFirstResponder(self) }
             }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSTextField {
        let f = Field()
        f.placeholderString = placeholder
        f.isBordered = false; f.drawsBackground = false; f.focusRingType = .none
        f.font = .systemFont(ofSize: 20)
        f.delegate = context.coordinator
        return f
    }
    func updateNSView(_ f: NSTextField, context: Context) {
        context.coordinator.owner = self
        if f.stringValue != state.query { f.stringValue = state.query }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var owner: SearchField
        init(_ owner: SearchField) { self.owner = owner }
        func controlTextDidChange(_ n: Notification) {
            if let f = n.object as? NSTextField { owner.state.query = f.stringValue }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            let s = owner.state, n = owner.count()
            switch selector {
            case #selector(NSResponder.moveDown(_:)): if n > 0 { s.selected = (s.selected + 1) % n }
            case #selector(NSResponder.moveUp(_:)): if n > 0 { s.selected = (s.selected + n - 1) % n }
            case #selector(NSResponder.insertNewline(_:)): owner.submit()
            case #selector(NSResponder.cancelOperation(_:)): control.window?.orderOut(nil)
            default: return false
            }
            return true
        }
    }
}
