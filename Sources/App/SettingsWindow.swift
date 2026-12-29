import AppKit
import Combine
import SwiftUI

// The settings window. Switches read and write each feature directly, so the menu and this window never disagree.
final class SettingsModel: ObservableObject {
    static let shared = SettingsModel()
    @Published var page = SettingsPage.general { didSet { if page != oldValue { Commands.shared.stopRecording() } } }

    func bind<T>(_ get: @escaping () -> T, _ set: @escaping (T) -> Void) -> Binding<T> {
        Binding(get: get, set: { [self] in set($0); objectWillChange.send() })
    }
}

enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "General", trackpad = "Trackpad", windows = "Windows", shortcuts = "Shortcuts", clipboard = "Clipboard"
    case finder = "Finder & Dock", mouse = "Mouse", sound = "Sound", awake = "Stay Awake"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .trackpad: "rectangle.and.hand.point.up.left"
        case .windows: "macwindow"
        case .shortcuts: "command"
        case .clipboard: "doc.on.clipboard"
        case .finder: "folder"
        case .mouse: "computermouse"
        case .sound: "speaker.wave.2"
        case .awake: "cup.and.saucer"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model = SettingsModel.shared
    @ObservedObject var awake = AutoAwake.shared
    @ObservedObject var commands = Commands.shared
    @ObservedObject var updater = Updater.shared
    @ObservedObject var layouts = Layouts.shared

    var body: some View {
        HStack(spacing: 0) {
            List(SettingsPage.allCases, selection: Binding(get: { Optional(model.page) }, set: { if let p = $0 { model.page = p } })) { p in
                Label(p.rawValue, systemImage: p.symbol).tag(p)
            }
            .listStyle(.sidebar)
            .frame(width: 180)
            Divider()
            Form { page }.formStyle(.grouped).frame(maxWidth: .infinity)
        }
        .frame(width: 700, height: 560)
    }

    @ViewBuilder private var page: some View {
        switch model.page {
        case .general: general
        case .trackpad: trackpad
        case .windows: windows
        case .shortcuts: shortcuts
        case .clipboard: clipboard
        case .finder: finder
        case .mouse: mouse
        case .sound: sound
        case .awake: stayAwake
        }
    }

    // ---- pages ----
    @ViewBuilder private var general: some View {
        Section {
            if LoginItem.isApp { Toggle("Open at login", isOn: model.bind({ LoginItem.on }, { LoginItem.on = $0 })) }
        }
        Section("Permissions") { PermissionRows() }
        // Only the downloaded app updates itself, so a copy built from source has no updates here.
        if Updater.current != nil {
            Section("Updates") {
                Toggle("Check for updates daily", isOn: $updater.enabled)
                HStack {
                    Text(updater.status.isEmpty ? "Version \(Updater.current ?? "")" : updater.status).foregroundStyle(.secondary)
                    Spacer()
                    if updater.available != nil { Button("Update…") { updater.install() }.disabled(updater.busy) }
                    else { Button("Check Now") { updater.check(manual: true) }.disabled(updater.busy) }
                }
            }
        }
        Section {
            HStack {
                Text("Abel's Mac Fix \(Updater.current ?? "(built from source)")")
                Spacer()
                Button("Show Log") { NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/Library/Logs/abels-mac-fix.log")) }
                Button("Setup…") { SetupWindow.show() }
            }
        }
    }

    @ViewBuilder private var trackpad: some View {
        Section {
            Toggle("Trackpad sliders", isOn: model.bind({ trackpadOn }, { trackpadOn = $0; Pref.set($0, "trackpadOn") }))
            PadPicture(edges: edges, width: edgeWidth).frame(height: 150).opacity(trackpadOn ? 1 : 0.4)
        } footer: { note("Hold ⌥ and slide one finger along an edge. Add the left ⇧ for steps four times finer.") }
        Section {
            edge("Left edge", .left)
            edge("Right edge", .right)
            edge("Top middle", .top)
            edge("Bottom middle", .bottom)
        }
        .disabled(!trackpadOn)
        Section {
            slider("Edge size", { Double((edgeWidth - 0.10) / 0.20) }) {
                edgeWidth = 0.10 + Float($0) * 0.20; bottomHeight = edgeWidth + 0.04; Pref.set(edgeWidth, "zoneSize")
            }
            slider("Speed", { Double((0.08 - stepDistance) / 0.055) }) { stepDistance = 0.08 - Float($0) * 0.055; Pref.set(stepDistance, "slideStep") }
        }
        .disabled(!trackpadOn)
    }

    @ViewBuilder private var windows: some View {
        Section {
            Toggle("Snap windows with shortcuts", isOn: model.bind({ WindowSnap.enabled }, { WindowSnap.enabled = $0 }))
            Toggle("Press a side again for a third, then two thirds", isOn: model.bind({ WindowSnap.cycles }, { WindowSnap.cycles = $0 }))
                .disabled(!WindowSnap.enabled)
            Toggle("The other window fills the rest", isOn: model.bind({ WindowSnap.pairs }, { WindowSnap.pairs = $0 }))
                .disabled(!WindowSnap.enabled || !WindowSnap.cycles)
            Picker("Space between windows", selection: model.bind({ Int(WindowSnap.gap) }, { WindowSnap.gap = CGFloat($0) })) {
                Text("None").tag(0); Text("Small").tag(6); Text("Medium").tag(12)
            }
        } footer: {
            HStack { note("Halves, quarters, thirds, centre and put back."); Button("See Shortcuts") { model.page = .shortcuts } }
        }
        Section {
            Toggle("Fit all windows with ⌥ Right ⇧", isOn: model.bind({ tilingOn }, { on in
                tilingOn = on; Pref.set(on, "tilingOn"); if !on && tiled { toggleTiling() }
            }))
            Toggle("With 3 windows, the one you click gets the big spot", isOn: model.bind({ bigSpotFollows }, { on in
                bigSpotFollows = on; Pref.set(on, "bigSpotFollows"); updateFocusTimer()
            })).disabled(!tilingOn)
        } footer: { note("Press again to put them all back. Only the screen you're working on changes.") }
        Section("Layouts") {
            ForEach(layouts.all) { LayoutRow(layout: $0) }
            Toggle("Open apps that aren't running", isOn: model.bind({ Layouts.opensApps }, { Layouts.opensApps = $0 }))
            HStack {
                note("Remembers where your windows are, so one shortcut puts them all back. Press it again to undo.")
                Spacer()
                Button("Save Windows…") { layouts.saveAs() }
            }
        }
        Section {
            // Turning it on first explains the side effect; it only turns on after "Turn On".
            Toggle("One-handed tiling with Right ⌥ and the arrows", isOn: model.bind({ OneHandTiling.enabled }, { on in
                if !on { OneHandTiling.enabled = false; return }
                DispatchQueue.main.async { if OneHandTiling.confirmTurnOn() { OneHandTiling.enabled = true }; model.objectWillChange.send() }
            }))
            Toggle("Hold ⌘Q to quit", isOn: model.bind({ HoldToQuit.enabled }, { HoldToQuit.enabled = $0 }))
        } footer: { note("← → halves, ↑ fills the screen, ↓ swaps the two halves. A quick ⌘Q does nothing; hold it half a second.") }
    }

    @ViewBuilder private var shortcuts: some View {
        if !commands.message.isEmpty || !commands.refused.isEmpty {
            Section {
                Label(commands.message.isEmpty ? "Another app already uses the shortcuts marked in orange." : commands.message,
                      systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
        }
        ForEach(Command.Group.allCases, id: \.self) { group in
            Section {
                ForEach(Commands.all.filter { $0.group == group }) { ShortcutRow(command: $0) }
            } header: { Text(group.rawValue) } footer: {
                if group == .windows, !WindowSnap.enabled { note("Window snapping is off, so these don't work right now.") }
            }
        }
        Section {
            HStack {
                note("Click a shortcut, then press the new keys. ⌫ removes it, ⎋ cancels.")
                Spacer()
                Button("Reset All") { commands.resetAll() }.disabled(!commands.anyChanged)
            }
        }
    }

    @ViewBuilder private var clipboard: some View {
        Section {
            Toggle("Clipboard history", isOn: model.bind({ Clipboard.shared.enabled }, { Clipboard.shared.setEnabled($0) }))
            Picker("Remember", selection: model.bind({ Clipboard.limit }, { Clipboard.limit = $0 })) {
                ForEach(Clipboard.sizes, id: \.self) { Text("\($0) copies").tag($0) }
            }
            Toggle("Paste straight away when you choose one", isOn: model.bind({ Clipboard.pastes }, { Clipboard.pastes = $0 }))
        } footer: {
            note("Everything is forgotten when the app quits, except texts you pin: those are saved unencrypted in a file only your account can read. Passwords marked by password managers are never recorded.")
        }
    }

    @ViewBuilder private var finder: some View {
        Section("Finder") {
            Toggle("Cut and paste files with ⌘X and ⌘V", isOn: model.bind({ FinderCut.enabled }, { FinderCut.enabled = $0 }))
            Toggle("Copy a file's path with ⌥⌘P", isOn: model.bind({ FinderCut.pathOn }, { FinderCut.pathOn = $0 }))
        }
        Section {
            Toggle("Click an app's Dock icon to hide it", isOn: model.bind({ DockClick.enabled }, { DockClick.enabled = $0 }))
            Toggle("Instant Dock popup", isOn: model.bind({ DockPopup.enabled }, { DockPopup.enabled = $0 }))
        } header: { Text("Dock") } footer: { note("A hidden Dock appears at once. The Dock restarts for a moment when you switch this.") }
        Section {
            Toggle("Drag to switch apps", isOn: model.bind({ DragRaise.enabled }, { DragRaise.enabled = $0 }))
            slider("Delay (slow to fast)", { DragRaise.sliderValue }) { DragRaise.setSlider($0) }.disabled(!DragRaise.enabled)
        } header: { Text("Dragging Files") } footer: { note("Rest a dragged file on a window or Dock icon and that app comes to the front. The Dock restarts for a moment when you switch this.") }
    }

    @ViewBuilder private var mouse: some View {
        Section {
            Toggle("Smooth scrolling", isOn: model.bind({ GameScroll.smooth }, { GameScroll.smooth = $0 }))
            Toggle("Reverse mouse scrolling", isOn: model.bind({ GameScroll.reverseMouse }, { GameScroll.reverseMouse = $0 }))
            Toggle("Shift-scroll fix in games", isOn: model.bind({ GameScroll.enabled }, { GameScroll.enabled = $0 }))
            Toggle("Side buttons go back and forward", isOn: model.bind({ MouseButtons.enabled }, { MouseButtons.enabled = $0 }))
        } footer: { note("Only the mouse changes, not the trackpad. Smooth scrolling is off in games; the game fix stops Shift + wheel scrolling sideways.") }
    }

    @ViewBuilder private var sound: some View {
        Section {
            if #available(macOS 14.2, *) {
                Toggle("Volume for each app, in the menu", isOn: model.bind({ AppAudio.shared.enabled }, { AppAudio.shared.enabled = $0 }))
            }
            Toggle("Remember the volume of each output", isOn: model.bind({ VolumeMemory.enabled }, { VolumeMemory.enabled = $0 }))
            Toggle("Mute the microphone with Right ⌥ M", isOn: model.bind({ MicMute.enabled }, { MicMute.enabled = $0 }))
            Toggle("Blink the Caps Lock light and show a red edge while muted", isOn: model.bind({ MicLight.enabled }, { MicLight.enabled = $0 }))
        } footer: { note("Muting covers every microphone and every app. The menu-bar icon turns into a crossed-out microphone. The blinking pauses while you type a password, and the red edge can show up when you share your whole screen.") }
        Section {
            Toggle("Turn Bluetooth off when the lid is closed", isOn: model.bind({ LidBluetooth.enabled }, { LidBluetooth.enabled = $0 }))
        } footer: { note("Bluetooth comes back when you open the lid.") }
    }

    @ViewBuilder private var stayAwake: some View {
        Section {
            if awake.apps.isEmpty { Text("No apps chosen").foregroundStyle(.secondary) }
            ForEach(awake.apps, id: \.self) { id in
                HStack {
                    if let icon = AutoAwake.icon(id) { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
                    Text(AutoAwake.name(id))
                    Spacer()
                    Button("Remove") { awake.remove(id) }
                }
            }
            Button("Add App…") { chooseApp() }
            Picker("When the task is done", selection: whenDone) {
                Text("Keep awake").tag(0)
                Text("Let it sleep").tag(1)
                Text("Sleep now").tag(2)
            }
            if awake.stopWhenDone {
                Toggle("Wait for downloads and Terminal", isOn: $awake.waitForBusy)
                // Only tools that aren't connected yet; connected ones need nothing more.
                ForEach(AgentHook.allCases.filter { !awake.connected.contains($0) }, id: \.self) { tool in
                    HStack {
                        Image(nsImage: tool.icon).resizable().scaledToFit().frame(width: 18, height: 18)
                        Text(tool.rawValue)
                        Spacer()
                        Button("Connect") { awake.connect(tool) }
                    }
                }
            }
        } header: { Text("Stay Awake While These Apps Run") } footer: {
            note((awake.status.isEmpty ? "" : awake.status + " ") + "Works with the lid closed (asks for your password once per launch). Connected coding agents always keep the Mac awake while they work.")
        }
        Section {
            Toggle("Glow around the screen", isOn: model.bind({ AgentGlow.enabled }, { AgentGlow.enabled = $0 }))
        } header: { Text("Coding Agents") } footer: { note("Yellow when an agent needs you, green when it's done. Turning it on adds hooks to Claude Code's settings.") }
    }

    // ---- pieces ----
    private func note(_ text: String) -> some View { Text(text).foregroundStyle(.secondary) }

    private func edge(_ name: String, _ zone: Zone) -> some View {
        Picker(name, selection: model.bind({ edges[zone] }, { edges[zone] = $0; edges.save() })) {
            ForEach(EdgeAction.allCases, id: \.self) { Text($0.title).tag($0) }
        }
    }

    private func slider(_ name: String, _ get: @escaping () -> Double, _ set: @escaping (Double) -> Void) -> some View {
        Slider(value: model.bind({ min(max(get(), 0), 1) }, set), in: 0...1) { Text(name) }
    }

    // One choice for "stop when done" and what happens then.
    private var whenDone: Binding<Int> {
        Binding(get: { !awake.stopWhenDone ? 0 : awake.sleepNow ? 2 : 1 },
                set: { awake.stopWhenDone = $0 != 0; if $0 != 0 { awake.sleepNow = $0 == 2 } })
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        if panel.runModal() == .OK { panel.urls.forEach(awake.add) }
    }
}

struct LayoutRow: View {
    let layout: Layout
    @ObservedObject var commands = Commands.shared

    var body: some View {
        let apps = layout.spots.reduce(into: [String]()) { if !$0.contains($1.app) { $0.append($1.app) } }
        HStack {
            Text(layout.name).lineLimit(1)
            ForEach(apps.prefix(6), id: \.self) { app in
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 18, height: 18)
                        .accessibilityLabel(url.deletingPathExtension().lastPathComponent)
                }
            }
            Spacer()
            Text(commands.shortcut(Layouts.command(layout))?.label ?? "").foregroundStyle(.secondary)
            Menu {
                Button("Use Now") { Layouts.shared.use(layout.id) }
                Button("Replace With Current Windows…") { Layouts.shared.update(layout.id) }
                Button("Rename…") { Layouts.shared.rename(layout.id) }
                Button("Change Shortcut") { SettingsModel.shared.page = .shortcuts }
                Divider()
                Button("Delete…") { Layouts.shared.delete(layout.id) }
            } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("Options for \(layout.name)")
        }
    }
}

struct ShortcutRow: View {
    let command: Command
    @ObservedObject var commands = Commands.shared

    var body: some View {
        let recording = commands.recording == command.id, now = commands.shortcut(command)
        HStack {
            Image(systemName: command.symbol).foregroundStyle(.secondary).frame(width: 24)
            Text(command.title)
            Spacer()
            if commands.isChanged(command), !recording {
                Button { commands.reset(command) } label: { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(.borderless).help("Back to \(command.preset?.label ?? "no shortcut")")
                    .accessibilityLabel("Reset \(command.title)")
            }
            Button { recording ? commands.stopRecording() : commands.record(command) } label: {
                Text(recording ? "Press keys…" : now?.label ?? "Add")
                    .foregroundStyle(recording ? Color.accentColor : commands.refused.contains(command.id) ? .orange : now == nil ? .secondary : .primary)
                    .frame(minWidth: 84)
            }
            .accessibilityLabel("Shortcut for \(command.title): \(now?.label ?? "none")")
        }
    }
}

// The menu's trackpad drawing, for the settings page. The values are passed in so it redraws when they change.
struct PadPicture: NSViewRepresentable {
    let edges: Edges, width: Float
    func makeNSView(context: Context) -> TrackpadPreview { let v = TrackpadPreview(); v.inset = 14; return v }
    func updateNSView(_ v: TrackpadPreview, context: Context) { v.needsDisplay = true }
}

enum SettingsWindow {
    private static var window: NSWindow?
    private static var closing: Any?

    static func show(_ page: SettingsPage? = nil) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 560),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Abel's Mac Fix Settings"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView())
            w.center()
            window = w
            // Never leave the shortcuts switched off because a recording was abandoned.
            closing = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: w, queue: .main) { _ in
                Commands.shared.stopRecording()
            }
        }
        if let page { SettingsModel.shared.page = page }
        SettingsModel.shared.objectWillChange.send()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
