import AppKit
import Combine
import SwiftUI

// The settings window, for options that don't need to be in the menu.
final class SettingsModel: ObservableObject {
    static let shared = SettingsModel()
    @Published var snapOn = WindowSnap.enabled { didSet { WindowSnap.enabled = snapOn } }
    @Published var finderCutOn = FinderCut.enabled { didSet { FinderCut.enabled = finderCutOn } }
    @Published var reverseMouse = GameScroll.reverseMouse { didSet { GameScroll.reverseMouse = reverseMouse } }
    @Published var sideButtons = MouseButtons.enabled { didSet { MouseButtons.enabled = sideButtons } }
    @Published var dockClick = DockClick.enabled { didSet { DockClick.enabled = dockClick } }
    @Published var agentGlow = AgentGlow.enabled { didSet { AgentGlow.enabled = agentGlow } }
}

struct SettingsView: View {
    @ObservedObject var model = SettingsModel.shared
    @ObservedObject var awake = AutoAwake.shared
    @ObservedObject var updater = Updater.shared

    var body: some View {
        Form {
            Section {
                Toggle("Window snapping shortcuts", isOn: $model.snapOn)
                Group {
                    shortcut("Left or right half", "⌃⌥", "← →")
                    shortcut("Fill the screen", "⌃⌥", "↩")
                    shortcut("Move to the other screen", "⌃⌥⌘", "← →")
                }
                .opacity(model.snapOn ? 1 : 0.4)
                Toggle("Click an app's Dock icon to hide it", isOn: $model.dockClick)
            } header: {
                Text("Windows")
            } footer: {
                Text("Clicking the icon of the app you're using hides its windows. Click it again to bring them back.").foregroundStyle(.secondary)
            }

            Section {
                Toggle("Cut and paste files", isOn: $model.finderCutOn)
                shortcut("Cut, then move here", "⌘", "X  ⌘ V").opacity(model.finderCutOn ? 1 : 0.4)
            } header: {
                Text("Finder")
            }

            Section {
                Toggle("Reverse mouse scrolling", isOn: $model.reverseMouse)
                Toggle("Side buttons go back and forward", isOn: $model.sideButtons)
            } header: {
                Text("Mouse")
            } footer: {
                Text("Reversing only changes the mouse wheel; the trackpad keeps the direction set in System Settings. The side buttons work in Finder, Safari, System Settings, the App Store and Music.").foregroundStyle(.secondary)
            }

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
                Toggle("Also with the lid closed (asks for your password)", isOn: $awake.lidClosed)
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
                Text(awake.status).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Glow around the screen", isOn: $model.agentGlow)
            } header: {
                Text("Coding Agents")
            } footer: {
                Text("Pulses red when Claude Code needs your permission or asks you something, and glows yellow for 2 minutes when an agent finishes. Turning it on adds a few hooks to Claude Code's settings; turning it off removes them. Codex and Gemini CLI glow yellow once connected above.").foregroundStyle(.secondary)
            }

            if Updater.current != nil {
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
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .frame(minHeight: 560)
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
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 640),
                             styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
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
