import AppKit
import Carbon.HIToolbox
import SwiftUI

// The clipboard history: type to search, arrows to choose, Return to paste into the app you're in.
struct ClipboardView: View {
    @ObservedObject var clip = Clipboard.shared
    @ObservedObject var state: ListState
    let pick: (ClipItem) -> Void
    private var list: [ClipItem] { Clipboard.matches(state.query, clip.items) }

    init(state: ListState, pick: @escaping (ClipItem) -> Void) { self.state = state; self.pick = pick }

    var body: some View {
        let list = self.list
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "doc.on.clipboard").font(.system(size: 17)).foregroundStyle(.secondary)
                SearchField(placeholder: "Search what you copied", state: state, count: { self.list.count }) {
                    let l = self.list
                    if l.indices.contains(state.selected) { pick(l[state.selected]) }
                }
            }
            .padding(.horizontal, 18).frame(height: 56)
            Divider()
            if list.isEmpty {
                Spacer()
                Text(!clip.enabled ? "Clipboard History is off" : clip.items.isEmpty ? "Nothing copied yet" : "Nothing matches “\(state.query)”")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { i, item in
                                Row(item: item, number: i < 9 ? i + 1 : nil, on: i == state.selected).id(item.id)
                                    .onTapGesture { pick(item) }
                                    .contextMenu {
                                        Button(item.pinned ? "Unpin" : "Pin") { clip.togglePin(item) }
                                        Button("Delete") { clip.remove(item) }
                                    }
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: state.selected) { i in if list.indices.contains(i) { proxy.scrollTo(list[i].id) } }
                }
            }
            Divider()
            HStack(spacing: 14) {
                Text(ClipboardWindow.willPaste ? "↩ Paste" : "↩ Copy")
                Text("⌘P Pin")
                Text("⌘⌫ Delete")
                Spacer()
                Button("Clear") { clip.clear() }.disabled(!clip.items.contains { !$0.pinned })
                    .help("Pinned entries stay")
            }
            .font(.callout).foregroundStyle(.secondary)
            .padding(.horizontal, 16).frame(height: 40)
        }
        .background(.regularMaterial)
    }

    struct Row: View {
        let item: ClipItem
        let number: Int?
        let on: Bool

        var body: some View {
            HStack(alignment: .center, spacing: 10) {
                if let c = item.color {
                    RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: c)).frame(width: 22, height: 22)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(.secondary.opacity(0.4)))
                }
                VStack(alignment: .leading, spacing: 3) {
                    if let text = item.text {
                        Text(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(400)).lineLimit(2)
                    } else if let thumb = item.thumb {
                        Image(nsImage: thumb).resizable().scaledToFit().frame(maxHeight: 80, alignment: .leading)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    } else { Text("Image") }
                    if let app = item.app {
                        Text(app).font(.caption).foregroundStyle(on ? Color.white.opacity(0.75) : .secondary)
                    }
                }
                Spacer(minLength: 8)
                if item.pinned { Image(systemName: "pin.fill").font(.caption) }
                if let number { Text("⌘\(number)").font(.caption).foregroundStyle(on ? Color.white.opacity(0.75) : .secondary) }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .foregroundStyle(on ? Color.white : .primary)
            .background(RoundedRectangle(cornerRadius: 8).fill(on ? Color.accentColor : Color.secondary.opacity(0.08)))
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
        }
    }
}

enum ClipboardWindow {
    private static var panel: KeyPanel?
    static var willPaste: Bool { Clipboard.pastes && AXIsProcessTrusted() }

    static func toggle() { if let p = panel, p.isVisible { p.orderOut(nil) } else { show() } }

    static func show() {
        let state = ListState()
        let p = KeyPanel.make(size: NSSize(width: 520, height: 500), ClipboardView(state: state, pick: pick))
        p.onKey = { e in key(e, state) }
        panel = p
        p.present()
    }

    // Copies it and, if that's on, pastes it into the app you're in.
    static func pick(_ item: ClipItem) {
        Clipboard.shared.copy(item)
        panel?.orderOut(nil)
        guard willPaste else { return }
        // A moment for the app underneath to get the keyboard back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down)
                e?.flags = .maskCommand
                e?.post(tap: .cghidEventTap)
            }
        }
    }

    // ⌘1 to ⌘9 pick a row, ⌘P pins and ⌘⌫ deletes the selected one.
    private static func key(_ e: NSEvent, _ state: ListState) -> Bool {
        guard e.modifierFlags.intersection([.command, .option, .control, .shift]) == .command else { return false }
        let list = Clipboard.matches(state.query, Clipboard.shared.items)
        let selected = list.indices.contains(state.selected) ? list[state.selected] : nil
        if Int(e.keyCode) == kVK_Delete, let selected {
            Clipboard.shared.remove(selected)
            state.selected = max(0, min(state.selected, list.count - 2))
            return true
        }
        guard let c = e.charactersIgnoringModifiers else { return false }
        if c == "p", let selected {
            Clipboard.shared.togglePin(selected)
            // follow the row to its new place
            state.selected = Clipboard.matches(state.query, Clipboard.shared.items).firstIndex { $0.id == selected.id } ?? 0
            return true
        }
        if let n = Int(c), n >= 1, n <= min(9, list.count) { pick(list[n - 1]); return true }
        return false
    }
}
