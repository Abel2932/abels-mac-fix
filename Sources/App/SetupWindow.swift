import AppKit
import SwiftUI

// Which permissions the app has, checked every second while a window shows them, so a row turns green by itself.
final class Permissions: ObservableObject {
    static let shared = Permissions()
    @Published private(set) var accessibility = AXIsProcessTrusted()
    @Published private(set) var input = CGPreflightListenEventAccess()
    var allGranted: Bool { accessibility && input }
    private var timer: Timer?
    private var viewers = 0

    func watch() {
        viewers += 1; check()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.check() }
    }
    func unwatch() {
        viewers -= 1
        if viewers <= 0 { viewers = 0; timer?.invalidate(); timer = nil }
    }
    private func check() {
        let a = AXIsProcessTrusted(), i = CGPreflightListenEventAccess()
        if a != accessibility { accessibility = a }
        if i != input { input = i }
    }
}

struct PermissionRows: View {
    @ObservedObject var state = Permissions.shared
    var body: some View {
        Group {
            row("Accessibility", "Moves windows, runs the trackpad sliders and mouse fixes, pastes for you", state.accessibility) {
                openPrivacySettings("Privacy_Accessibility")
            }
            row("Input Monitoring", "Only for the Option + Right Shift shortcut", state.input) {
                _ = CGRequestListenEventAccess()  // adds the app to the list
                openPrivacySettings("Privacy_ListenEvent")
            }
        }
        .onAppear { state.watch() }.onDisappear { state.unwatch() }
    }

    private func row(_ name: String, _ why: String, _ ok: Bool, _ open: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.title2).foregroundStyle(ok ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(why).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if ok { Text("Allowed").foregroundStyle(.secondary) } else { Button("Open Settings", action: open) }
        }
        .accessibilityElement(children: .contain)
    }
}

struct SetupView: View {
    @ObservedObject var state = Permissions.shared
    @ObservedObject var model = SettingsModel.shared
    @ObservedObject var commands = Commands.shared

    private func keys(_ id: String) -> String {
        Commands.all.first { $0.id == id }.flatMap(commands.shortcut)?.label ?? "no shortcut"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Set up Abel's Mac Fix").font(.title2.bold())
                    Text("It lives in the menu bar: look for the small trackpad.").foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 24).padding(.top, 22)
            Form {
                Section {
                    PermissionRows()
                } header: { Text("1. Allow two things") } footer: {
                    Text(state.allGranted ? "All set." : "If Abel's Mac Fix isn't in the list, drag it in from Finder.").foregroundStyle(.secondary)
                    if !state.allGranted {
                        Button("Show the App in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
                    }
                }
                Section {
                    if LoginItem.isApp { Toggle("Open at login", isOn: model.bind({ LoginItem.on }, { LoginItem.on = $0 })) }
                } header: { Text("2. Make it yours") }
                Section {
                    tip("Do anything by typing", keys("quick"))
                    tip("Left half of the screen, again for a third", keys("left"))
                    tip("Paste something you copied earlier", keys("clipboard"))
                    tip("Change volume or brightness", "⌥ + slide along an edge")
                } header: { Text("3. Try these") }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Done") { SetupWindow.close() }.keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24).padding(.bottom, 18)
        }
        .frame(width: 560, height: 700)
    }

    private func tip(_ what: String, _ keys: String) -> some View {
        HStack { Text(what); Spacer(); Text(keys).foregroundStyle(.secondary) }
    }
}

enum SetupWindow {
    private static var window: NSWindow?

    // At the first start, and later only if Accessibility is missing.
    static func showIfNeeded() {
        guard !Pref.bool("setupDone", default: false) || !AXIsProcessTrusted() else { return }
        DispatchQueue.main.async { show() }
    }
    static func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 700), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Setup"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SetupView())
            w.center()
            window = w
        }
        Pref.set(true, "setupDone")
        SettingsModel.shared.objectWillChange.send()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
    static func close() { window?.close() }
}
