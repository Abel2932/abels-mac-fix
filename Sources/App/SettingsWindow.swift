import AppKit
import Combine
import SwiftUI

// The settings window, for options that don't need to be in the menu.
final class SettingsModel: ObservableObject {
    static let shared = SettingsModel()
    @Published var snapOn = WindowSnap.enabled { didSet { WindowSnap.enabled = snapOn } }
    @Published var finderCutOn = FinderCut.enabled { didSet { FinderCut.enabled = finderCutOn } }
    @Published var reverseMouse = GameScroll.reverseMouse { didSet { GameScroll.reverseMouse = reverseMouse } }
    @Published var gameFix = GameScroll.enabled { didSet { GameScroll.enabled = gameFix } }
    @Published var tiling = tilingOn { didSet { tilingOn = tiling; Pref.set(tiling, "tilingOn"); if !tiling && tiled { toggleTiling() } } }
    @Published var bigSpot = bigSpotFollows { didSet { bigSpotFollows = bigSpot; Pref.set(bigSpot, "bigSpotFollows"); updateFocusTimer() } }
    @Published var smoothScroll = GameScroll.smooth { didSet { GameScroll.smooth = smoothScroll } }
    @Published var finderPathOn = FinderCut.pathOn { didSet { FinderCut.pathOn = finderPathOn } }
    @Published var rememberVolume = VolumeMemory.enabled { didSet { VolumeMemory.enabled = rememberVolume } }
    @Published var lidBluetooth = LidBluetooth.enabled { didSet { LidBluetooth.enabled = lidBluetooth } }
    @Published var holdToQuit = HoldToQuit.enabled { didSet { HoldToQuit.enabled = holdToQuit } }
    @Published var dockPopup = DockPopup.enabled { didSet { DockPopup.enabled = dockPopup } }
    @Published var sideButtons = MouseButtons.enabled { didSet { MouseButtons.enabled = sideButtons } }
    @Published var dockClick = DockClick.enabled { didSet { DockClick.enabled = dockClick } }
    @Published var oneHand = OneHandTiling.enabled { didSet { OneHandTiling.enabled = oneHand } }
    @Published var agentGlow = AgentGlow.enabled { didSet { AgentGlow.enabled = agentGlow } }
}

struct SettingsView: View {
    @ObservedObject var model = SettingsModel.shared
    @ObservedObject var awake = AutoAwake.shared
    @ObservedObject var updater = Updater.shared

    // Tabs keep each page short enough to fit without scrolling.
    var body: some View {
        TabView {
            Form {
            Section {
                Toggle("Fit all windows", isOn: $model.tiling)
                shortcut("Fit all windows (again to undo)", "⌥", "Right ⇧").opacity(model.tiling ? 1 : 0.4)
                Toggle("With 3 windows, the one you click gets the big spot", isOn: $model.bigSpot).disabled(!model.tiling)
                Group {
                    shortcut("Left or right half", "⌃⌥", "← →")
                    shortcut("Fill the screen", "⌃⌥", "↩")
                    shortcut("Move to the other screen", "⌃⌥⌘", "← →")
                }
                .opacity(model.snapOn ? 1 : 0.4)
                // Turning it on first explains the side effect; it only turns on after "Turn On".
                Toggle("One-handed tiling", isOn: Binding(get: { model.oneHand }, set: { on in
                    if !on { model.oneHand = false; return }
                    DispatchQueue.main.async { if OneHandTiling.confirmTurnOn() { model.oneHand = true } }
                }))
                shortcut("Half, fill, swap", "Right ⌥", "← → ↑ ↓").opacity(model.oneHand ? 1 : 0.4)
                Toggle("Click an app's Dock icon to hide it", isOn: $model.dockClick)
                Toggle("Instant Dock popup", isOn: $model.dockPopup)
                Toggle("Hold ⌘Q to quit", isOn: $model.holdToQuit)
            } header: {
                Text("Windows")
            } footer: {
                Text("Click a Dock icon again to bring the windows back. The hidden Dock appears at once. A quick ⌘Q does nothing; hold it half a second.").foregroundStyle(.secondary)
            }

            Section {
                Toggle("Cut and paste files", isOn: $model.finderCutOn)
                shortcut("Cut, then move here", "⌘", "X  ⌘ V").opacity(model.finderCutOn ? 1 : 0.4)
                Toggle("Copy a file's path", isOn: $model.finderPathOn)
                shortcut("Copy path", "⌥⌘", "P").opacity(model.finderPathOn ? 1 : 0.4)
            } header: {
                Text("Finder")
            } footer: {
                Text("Show Path Bar stays in Finder's View menu.").foregroundStyle(.secondary)
            }

            }
            .formStyle(.grouped)
            .tabItem { Label("Windows", systemImage: "macwindow") }

            Form {
            Section {
                Toggle("Smooth scrolling", isOn: $model.smoothScroll)
                Toggle("Shift-scroll fix in games", isOn: $model.gameFix)
                Toggle("Reverse mouse scrolling", isOn: $model.reverseMouse)
                Toggle("Side buttons go back and forward", isOn: $model.sideButtons)
            } header: {
                Text("Mouse")
            } footer: {
                Text("Only the mouse wheel changes, not the trackpad. Smooth scrolling is off in games; the game fix stops Shift + wheel scrolling sideways.").foregroundStyle(.secondary)
            }

            Section {
                Toggle("Remember the volume of each output", isOn: $model.rememberVolume)
                Toggle("Turn Bluetooth off when the lid is closed", isOn: $model.lidBluetooth)
            } header: {
                Text("Sound and Bluetooth")
            } footer: {
                Text("Bluetooth comes back when you open the lid.").foregroundStyle(.secondary)
            }

            }
            .formStyle(.grouped)
            .tabItem { Label("Mouse & Sound", systemImage: "computermouse") }

            Form {
            Section {
                if awake.apps.isEmpty {
                    Text("No apps chosen").foregroundStyle(.secondary)
                }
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
                }
                if awake.stopWhenDone {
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
            } header: {
                Text("Stay Awake While These Apps Run")
            } footer: {
                Text((awake.status.isEmpty ? "" : awake.status + " ") + "Works with the lid closed (asks for your password once per launch). Connected coding agents always keep the Mac awake while they work.").foregroundStyle(.secondary)
            }

            Section {
                Toggle("Glow around the screen", isOn: $model.agentGlow)
            } header: {
                Text("Coding Agents")
            } footer: {
                Text("Red when an agent needs you, yellow when it's done.").foregroundStyle(.secondary)
            }

            }
            .formStyle(.grouped)
            .tabItem { Label("Stay Awake", systemImage: "moon.zzz") }

            // Only the downloaded app updates itself, so a copy built from source gets no Updates tab.
            if Updater.current != nil {
            Form {
                Section {
                    Toggle("Check for updates daily", isOn: $updater.enabled)
                    HStack {
                        Text(updater.status.isEmpty ? "Version \(Updater.current ?? "")" : updater.status)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if updater.available != nil {
                            Button("Update…") { updater.install() }.disabled(updater.busy)
                        } else {
                            Button("Check Now") { updater.check(manual: true) }.disabled(updater.busy)
                        }
                    }
                } header: {
                    Text("Updates")
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("Updates", systemImage: "arrow.down.circle") }
            }
        }
        .frame(width: 460, height: 470)
    }

    // One choice for "stop when done" and what happens then.
    private var whenDone: Binding<Int> {
        Binding(get: { !awake.stopWhenDone ? 0 : awake.sleepNow ? 2 : 1 },
                set: { awake.stopWhenDone = $0 != 0; if $0 != 0 { awake.sleepNow = $0 == 2 } })
    }

    private func shortcut(_ name: String, _ mods: String, _ keys: String) -> some View {
        HStack {
            Text(name)
            Spacer()
            Text("\(mods) \(keys)").font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
        }
        .padding(.leading, 20)  // indented under its switch, so shortcuts don't look like settings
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

enum SettingsWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 470),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Abel's Mac Fix Settings"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView())
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
