import AppKit
import Combine
import Darwin

// Stay awake while chosen apps are running (e.g. a long build or a coding agent), and let the Mac sleep once their
// task is done. "Done" comes from a coding agent itself (a hook that runs when it finishes) or, for any other app,
// from the app being quiet for 10 minutes. Before sleeping it also waits for downloads and Terminal commands.
// It always uses Stay Awake's lid-closed mode, so closing the lid never stops the work; that asks for the password
// once per app launch. Connected coding agents (Claude Code, Codex, Gemini CLI) keep the Mac awake while they work
// even with no apps chosen.
final class AutoAwake: ObservableObject {
    static let shared = AutoAwake()

    @Published private(set) var apps: [String] = Pref.d.stringArray(forKey: "awakeApps") ?? []  // bundle IDs
    @Published var stopWhenDone = Pref.bool("awakeStopWhenDone", default: true) {
        didSet { Pref.set(stopWhenDone, "awakeStopWhenDone"); taskDone = false; check() }
    }
    @Published var sleepNow = Pref.bool("awakeSleepNow", default: false) { didSet { Pref.set(sleepNow, "awakeSleepNow") } }
    @Published var waitForBusy = Pref.bool("awakeWaitForBusy", default: true) { didSet { Pref.set(waitForBusy, "awakeWaitForBusy") } }
    @Published private(set) var status = ""
    @Published private(set) var connected: Set<AgentHook> = Set(AgentHook.allCases.filter(\.isConnected))

    private var startedLidMode = false
    private var userTurnedOff = false   // the Stay Awake switch was turned off by hand during the current task
    private var passwordDeclined = false  // the password for lid mode was cancelled: don't ask again until the apps quit
    private var taskDone = false        // the chosen apps' task finished; stay asleep-able until a new one starts
    private var doneRequested = false   // finished, but waiting for downloads / Terminal commands
    private var quietSamples = 0
    private let watcher = BusyWatcher()
    private var lastStart = AgentHook.modified(AgentHook.startFile)
    private var lastDone = AgentHook.modified(AgentHook.doneFile)
    private static let sampleSeconds = 30.0, quietSamplesNeeded = 20  // 20 x 30 s = 10 minutes
    private static let extendMinutes = 5  // lid mode is kept a few minutes ahead and extended every sample

    func start() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let id = app?.bundleIdentifier, self?.apps.contains(id) == true { self?.newTask() }
            self?.check()
        }
        nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.check()
        }
        Timer.scheduledTimer(withTimeInterval: Self.sampleSeconds, repeats: true) { [weak self] _ in self?.sample() }.tolerance = 5
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.watchHooks() }.tolerance = 1
        check()
    }

    // ---- chosen apps ----
    func add(_ url: URL) {
        guard let id = Bundle(url: url)?.bundleIdentifier, !apps.contains(id) else { return }
        apps.append(id)
        Pref.set(apps, "awakeApps")
        newTask()
        check()
    }

    func remove(_ id: String) {
        apps.removeAll { $0 == id }
        Pref.set(apps, "awakeApps")
        check()
    }

    static func name(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    static func icon(_ id: String) -> NSImage? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { NSWorkspace.shared.icon(forFile: $0.path) }
    }

    func connect(_ tool: AgentHook) {
        tool.connect()
        if tool.isConnected { connected.insert(tool) }
    }

    // Called when a Stay Awake time is picked (or the switch turned on) by hand. That timer takes priority:
    // a finished task never ends it early or puts the Mac to sleep while it runs.
    func userChoseTimer() {
        startedLidMode = false
        userTurnedOff = false
    }

    // A Stay Awake timer picked by hand is running.
    private var manualTimer: Date? { startedLidMode ? nil : StayAwake.until }

    // Called when the Stay Awake switch is turned off by hand: respect that until a coding agent starts a new task
    // or the chosen apps quit.
    func userTurnedOffStayAwake() {
        if startedLidMode { userTurnedOff = true; startedLidMode = false }
    }

    // ---- task start / done ----
    private func newTask() {
        taskDone = false
        doneRequested = false
        quietSamples = 0
    }

    private func watchHooks() {
        guard !connected.isEmpty else { return }
        let start = AgentHook.modified(AgentHook.startFile), done = AgentHook.modified(AgentHook.doneFile)
        if start > lastStart { lastStart = start; userTurnedOff = false; newTask(); check() }
        if done > lastDone { lastDone = done; if stopWhenDone && !taskDone { doneRequested = true; check() } }
    }

    // A coding agent's task is in progress: started after the last finish. A start with no finish for 3 hours
    // (the agent was killed, so its finish hook never ran) stops counting, so the Mac can't stay up forever.
    private static let agentMaxHours = 3.0
    private var agentWorking: Bool {
        !connected.isEmpty && lastStart > lastDone && Date().timeIntervalSince(lastStart) < Self.agentMaxHours * 3600
    }

    private func runningChosen() -> [NSRunningApplication] {
        apps.isEmpty ? [] : NSWorkspace.shared.runningApplications.filter { app in app.bundleIdentifier.map(apps.contains) ?? false }
    }

    private func sample() {
        let chosen = runningChosen()
        // Measuring is only needed while a chosen app runs and its task can finish.
        guard !chosen.isEmpty, stopWhenDone else { watcher.reset(); check(); return }
        watcher.sample(appPids: chosen.map(\.processIdentifier))
        if taskDone && watcher.appCPU > 0.2 { newTask() }  // the app got busy again: a new task
        if !taskDone && !doneRequested && !agentWorking {
            quietSamples = watcher.appCPU < 0.03 ? quietSamples + 1 : 0
            if quietSamples >= Self.quietSamplesNeeded { doneRequested = true }
        }
        check()
    }

    // ---- keeping the Mac awake ----
    private func check() {
        let chosen = runningChosen()
        // A connected coding agent always keeps the Mac awake while it works, with the lid closed too, whether or
        // not any app is chosen above, so closing the lid never stops an agent mid-task.
        if agentWorking && chosen.isEmpty {
            status = "Keeping the Mac awake while a coding agent works, lid closed too."
            hold()
            return
        }
        guard let first = chosen.first else {
            userTurnedOff = false
            passwordDeclined = false
            newTask()
            release()
            status = "The Mac sleeps normally when none of them is running."
            return
        }
        let name = first.localizedName ?? "an app"

        if doneRequested {
            if waitForBusy, let busy = watcher.busyReason {
                status = "\(name) is done. Waiting for \(busy) to finish."
            } else {
                doneRequested = false
                taskDone = true
                release()
                if sleepNow && manualTimer == nil { Self.sleep() }
            }
        }
        if taskDone {
            if StayAwake.isEndless && !startedLidMode {
                status = "\(name)'s task is done. Stay Awake stays on until you turn it off, as you chose."
            } else if let until = manualTimer {
                let time = DateFormatter.localizedString(from: until, dateStyle: .none, timeStyle: .short)
                status = "\(name)'s task is done. Stay Awake stays on until \(time), as you chose."
            } else {
                status = "\(name)'s task is done, so the Mac can sleep."
            }
            return
        }
        if !doneRequested { status = "Keeping the Mac awake for \(name)." }
        hold()
    }

    private func hold() {
        if !userTurnedOff, !passwordDeclined, startedLidMode || StayAwake.until == nil {  // don't take over a timer picked by hand
            startedLidMode = true
            StayAwake.turnOn(minutes: Self.extendMinutes) { [weak self] ok in
                if !ok { self?.startedLidMode = false; self?.passwordDeclined = true }  // password cancelled: don't ask again
            }
        }
    }

    private func release() {
        if startedLidMode { StayAwake.turnOff(); startedLidMode = false }
    }

    private static func sleep() {
        // After lid mode is turned off, give its helper a moment to turn sleep back on.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            p.arguments = ["sleepnow"]
            try? p.run()
        }
    }
}

// Works out whether something is still busy: downloads (network traffic) and commands running in a Terminal
// window. Also measures how busy the chosen apps are (including programs they started, like a build).
final class BusyWatcher {
    private var lastCPU: [pid_t: UInt64] = [:]   // CPU time in nanoseconds, per process
    private var lastSample = DispatchTime.now().uptimeNanoseconds
    private var netHistory: [(time: UInt64, bytes: UInt64)] = []
    private(set) var appCPU = 0.0       // chosen apps' share of one CPU core since the last sample
    private(set) var terminalCPU = 0.0  // same for commands running in Terminal windows
    private(set) var netRate = 0.0      // bytes per second over the last minute

    // Forget earlier measurements (nothing is watched for a while).
    func reset() {
        lastCPU = [:]; netHistory = []
        appCPU = 0; terminalCPU = 0; netRate = 0
    }

    var busyReason: String? {
        if netRate > 50_000 { return "a download" }
        if terminalCPU > 0.03 { return "a Terminal command" }
        return nil
    }

    func sample(appPids: [pid_t]) {
        let now = DispatchTime.now().uptimeNanoseconds
        let elapsed = Double(now - lastSample)
        lastSample = now

        let procs = Self.processes()
        var cpu: [pid_t: UInt64] = [:]
        var children: [pid_t: [pid_t]] = [:]
        for p in procs {
            cpu[p.pid] = p.cpu
            children[p.ppid, default: []].append(p.pid)
        }
        func delta(_ pid: pid_t) -> UInt64 {
            guard let c = cpu[pid], let old = lastCPU[pid], c >= old else { return 0 }
            return c - old
        }
        func treeDelta(_ roots: [pid_t]) -> UInt64 {
            var total: UInt64 = 0, stack = roots, seen = Set<pid_t>()
            while let pid = stack.popLast() {
                guard seen.insert(pid).inserted else { continue }
                total += delta(pid)
                stack += children[pid] ?? []
            }
            return total
        }
        // Terminal commands: the foreground job of each Terminal window, unless it's just the shell prompt.
        let shells: Set<String> = ["zsh", "bash", "sh", "fish", "tcsh", "csh", "login", "-zsh", "-bash"]
        let jobs = procs.filter { $0.foreground && !shells.contains($0.name) }.map(\.pid)
        if elapsed > 0 && !lastCPU.isEmpty {
            appCPU = Double(treeDelta(appPids)) / elapsed
            terminalCPU = Double(treeDelta(jobs)) / elapsed
        }
        lastCPU = cpu

        netHistory.append((now, Self.networkBytes()))
        netHistory.removeAll { now - $0.time > 65_000_000_000 }
        if let first = netHistory.first, let last = netHistory.last, last.time > first.time, last.bytes >= first.bytes {
            netRate = Double(last.bytes - first.bytes) / (Double(last.time - first.time) / 1e9)
        }
    }

    private struct Proc { let pid: pid_t; let ppid: pid_t; let cpu: UInt64; let foreground: Bool; let name: String }

    // This user's processes, with their parent, CPU time and whether they're a Terminal window's foreground job.
    private static let timebase: mach_timebase_info_data_t = { var t = mach_timebase_info_data_t(); mach_timebase_info(&t); return t }()

    private static func processes() -> [Proc] {
        var pids = [pid_t](repeating: 0, count: 4096)
        let n = Int(proc_listallpids(&pids, Int32(MemoryLayout<pid_t>.size * pids.count)))
        var result: [Proc] = []
        for pid in pids.prefix(max(n, 0)) where pid > 0 {
            var bsd = proc_bsdinfo()
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0,
                  bsd.pbi_uid == getuid() else { continue }
            var task = proc_taskinfo()
            let ticks = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &task, Int32(MemoryLayout<proc_taskinfo>.size)) > 0
                ? task.pti_total_user + task.pti_total_system : 0
            let cpu = ticks * UInt64(timebase.numer) / UInt64(timebase.denom)  // clock ticks to nanoseconds
            let name = withUnsafeBytes(of: bsd.pbi_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            let onTerminal = bsd.e_tdev != UInt32.max && bsd.e_tdev != 0
            result.append(Proc(pid: pid, ppid: pid_t(bsd.pbi_ppid), cpu: cpu,
                               foreground: onTerminal && bsd.pbi_pgid == bsd.e_tpgid, name: name))
        }
        return result
    }

    // Total bytes sent and received on all network interfaces except the loopback.
    private static func networkBytes() -> UInt64 {
        var total: UInt64 = 0
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0 else { return 0 }
        defer { freeifaddrs(ifap) }
        var p = ifap
        while let ifa = p {
            if ifa.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), let data = ifa.pointee.ifa_data,
               !String(cString: ifa.pointee.ifa_name).hasPrefix("lo") {
                let d = data.assumingMemoryBound(to: if_data.self).pointee
                total += UInt64(d.ifi_ibytes) + UInt64(d.ifi_obytes)
            }
            p = ifa.pointee.ifa_next
        }
        return total
    }
}

// Coding agents tell the app when a task starts and finishes, through hooks in their own settings that touch
// these two files. All of them share the files: whichever one is working keeps the Mac awake.
enum AgentHook: String, CaseIterable, Hashable {
    case claude = "Claude Code", codex = "Codex", gemini = "Gemini CLI"

    static let startFile = NSHomeDirectory() + "/Library/Caches/com.trackpadzones.task-start"
    static let doneFile = NSHomeDirectory() + "/Library/Caches/com.trackpadzones.task-done"

    // Asked every second, so it reads only the date and not everything else about the file.
    static func modified(_ path: String) -> Date {
        var s = stat()
        guard stat(path, &s) == 0 else { return .distantPast }
        return Date(timeIntervalSince1970: Double(s.st_mtimespec.tv_sec) + Double(s.st_mtimespec.tv_nsec) / 1e9)
    }

    // The tool's Mac app icon if that app is installed, otherwise a Terminal symbol (these are command-line tools).
    var icon: NSImage {
        let apps: [String] = switch self {
        case .claude: ["com.anthropic.claudefordesktop"]
        case .codex: ["com.openai.codex", "com.openai.chat"]
        case .gemini: []
        }
        if let url = apps.lazy.compactMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }).first {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(systemSymbolName: "terminal", accessibilityDescription: nil) ?? NSImage()
    }

    private var settingsFile: String {
        switch self {
        case .claude: NSHomeDirectory() + "/.claude/settings.json"
        case .codex: NSHomeDirectory() + "/.codex/hooks.json"
        case .gemini: NSHomeDirectory() + "/.gemini/settings.json"
        }
    }

    // The hook events for "the user sent a prompt" and "the agent finished its turn".
    private var events: (start: String, done: String) {
        switch self {
        case .claude, .codex: ("UserPromptSubmit", "Stop")
        case .gemini: ("BeforeAgent", "AfterAgent")
        }
    }

    var isConnected: Bool {
        (try? String(contentsOfFile: settingsFile, encoding: .utf8))?.contains("com.trackpadzones.task-done") ?? false
    }

    // Adds the two hooks to the tool's settings, keeping everything already there.
    func connect() {
        guard !isConnected else { return }
        editHooks { hooks in
            for (event, file) in [(events.start, "task-start"), (events.done, "task-done")] {
                // Gemini CLI reads a hook's output as JSON, so that one prints an empty object.
                let command = "touch \"$HOME/Library/Caches/com.trackpadzones.\(file)\"" + (self == .gemini ? "; echo {}" : "")
                var hook: [String: Any] = ["type": "command", "command": command]
                if self == .gemini { hook["name"] = "abels-mac-fix-\(file)" }
                hooks[event] = (hooks[event] as? [Any] ?? []) + [["hooks": [hook]]]
            }
        }
    }

    // ---- the screen-edge glow (Claude Code only) ----
    // A message that may need you (a permission prompt, a question) is saved whole; it's small and holds no
    // command output. The others save only the session's id, so the glow knows which session moved on.
    static let glowMark = "com.trackpadzones.glow-"
    static func glowHooks() -> [(event: String, matcher: String?, command: String)] {
        // Each also adds a last line with the agent's process number ($PPID), so the glow knows which app it runs in.
        let file = { (name: String) in "\"$HOME/Library/Caches/\(glowMark)\(name)\"" }
        let whole = { (name: String) in "{ cat; printf '\\n%s' \"$PPID\"; } > \(file(name))" }
        let id = { (name: String) in
            "{ /usr/bin/plutil -extract session_id raw -o - - 2>/dev/null; printf '\\n%s' \"$PPID\"; } > \(file(name))" }
        return [("Notification", nil, whole("attention")),
                ("PreToolUse", "AskUserQuestion", whole("attention")),
                ("PostToolUse", nil, id("resume")),
                ("UserPromptSubmit", nil, id("resume")),
                ("Stop", nil, id("done"))]
    }

    var hasGlowHooks: Bool {
        (try? String(contentsOfFile: settingsFile, encoding: .utf8))?.contains(Self.glowMark) ?? false
    }

    // Adds the glow hooks, replacing ones from an older version. Only when the tool is installed (its settings
    // folder exists).
    func updateGlowHooks() {
        let current = (try? String(contentsOfFile: settingsFile, encoding: .utf8)) ?? ""
        if hasGlowHooks && Self.glowHooks().allSatisfy({ current.contains(Self.escaped($0.command)) }) { return }
        removeGlowHooks()
        addGlowHooks()
    }

    // A command as it appears inside the settings file's JSON.
    static func escaped(_ command: String) -> String {
        let d = (try? JSONSerialization.data(withJSONObject: [command], options: .withoutEscapingSlashes)) ?? Data()
        return String(String(decoding: d, as: UTF8.self).dropFirst(2).dropLast(2))
    }

    private func addGlowHooks() {
        guard self == .claude, !hasGlowHooks,
              FileManager.default.fileExists(atPath: (settingsFile as NSString).deletingLastPathComponent) else { return }
        editHooks { hooks in
            for h in Self.glowHooks() {
                var entry: [String: Any] = ["hooks": [["type": "command", "command": h.command]]]
                if let m = h.matcher { entry["matcher"] = m }
                hooks[h.event] = (hooks[h.event] as? [Any] ?? []) + [entry]
            }
        }
    }

    func removeGlowHooks() {
        guard hasGlowHooks else { return }
        editHooks { hooks in hooks = Self.withoutGlowHooks(hooks) }
    }

    // Drops every hook entry that runs one of the glow commands, and events left with no entries.
    static func withoutGlowHooks(_ hooks: [String: Any]) -> [String: Any] {
        var out: [String: Any] = [:]
        for (event, value) in hooks {
            guard let list = value as? [Any] else { out[event] = value; continue }
            let kept = list.filter { entry in
                let cmds = ((entry as? [String: Any])?["hooks"] as? [Any] ?? []).compactMap { ($0 as? [String: Any])?["command"] as? String }
                return !cmds.contains { $0.contains(glowMark) }
            }
            if !kept.isEmpty { out[event] = kept }
        }
        return out
    }

    // Changes the "hooks" part of the tool's settings, keeping everything else. A private copy of the file as it
    // was before the first change is kept next to it.
    private func editHooks(_ change: (inout [String: Any]) -> Void) {
        let fm = FileManager.default
        try? fm.createDirectory(atPath: (settingsFile as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        var settings: [String: Any] = [:]
        if let data = fm.contents(atPath: settingsFile) {
            guard let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                print("\(rawValue) settings aren't valid JSON; not changing them"); return
            }
            settings = parsed
            // The settings can hold private values, so the copy is readable by this user only, like the original.
            let backup = settingsFile + ".before-abels-mac-fix"
            if !fm.fileExists(atPath: backup) {
                fm.createFile(atPath: backup, contents: data, attributes: [.posixPermissions: 0o600])
                try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup)
            }
        }
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        change(&hooks)
        settings["hooks"] = hooks.isEmpty ? nil : hooks
        guard let out = try? JSONSerialization.data(withJSONObject: settings,
                                                    options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return }
        try? out.write(to: URL(fileURLWithPath: settingsFile), options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: settingsFile)
    }
}
