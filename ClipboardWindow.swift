import AppKit
import Carbon.HIToolbox
import SwiftUI

// The clipboard history window. Click an entry to copy it again; the window closes so you can paste right away.
struct ClipboardView: View {
    @ObservedObject var clip = Clipboard.shared
    let copied: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if clip.items.isEmpty {
                Spacer()
                Text(clip.enabled ? "Nothing copied yet" : "Clipboard History is off")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(clip.items) { item in Row(item: item) { clip.copy(item); copied() } }
                    }
                    .padding(10)
                }
            }
            Divider()
            HStack {
                Text("\(clip.items.count) of \(Clipboard.limit)").foregroundStyle(.secondary)
                Spacer()
                Button("Clear") { clip.clear() }.disabled(clip.items.isEmpty)
            }
            .padding(10)
        }
        .frame(minWidth: 320, minHeight: 260)
    }

    struct Row: View {
        let item: ClipItem
        let pick: () -> Void

        var body: some View {
            Button(action: pick) {
                Group {
                    if let text = item.text {
                        Text(text.trimmingCharacters(in: .whitespacesAndNewlines)).lineLimit(3)
                    } else if let thumb = item.thumb {
                        Image(nsImage: thumb).resizable().scaledToFit().frame(maxHeight: 90)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    } else {
                        Text("Image").foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(RowStyle())
            .help("Click to copy")
        }
    }

    // Highlights while pressed (no @State needed, so it builds with the Command Line Tools alone).
    struct RowStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 8)
                    .fill(configuration.isPressed ? Color.accentColor.opacity(0.35) : Color.secondary.opacity(0.12)))
                .contentShape(Rectangle())
        }
    }
}

enum ClipboardWindow {
    private static var window: NSWindow?
    // Option-Command-C opens the window from anywhere (press it again to close it).
    static func registerShortcut() {
        if HotKeys.register(kVK_ANSI_C, cmdKey | optionKey, toggle) == nil {
            print("Option-Command-C is taken by another app")
        }
    }

    static func toggle() {
        if let w = window, w.isVisible, w.isKeyWindow { w.close(); NSApp.hide(nil) } else { show() }
    }

    static func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 460),
                             styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Clipboard History"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: ClipboardView(copied: {
                window?.close()
                NSApp.hide(nil)  // hands focus back to the app you were in, ready to paste
            }))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
