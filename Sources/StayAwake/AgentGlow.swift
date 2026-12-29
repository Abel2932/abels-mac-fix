import AppKit
import Darwin
import QuartzCore

// A glow around the edges of every screen for coding agents: yellow and pulsing while one waits for you (a permission
// prompt or a question), green for 2 minutes after one finishes a task. It only draws on top of the screen, in a
// window that clicks pass through; it never reads what's on the screen.
//
// The signals come from hooks in the agent's own settings (see AgentHook): each writes a small file in Caches, and
// this checks those files once a second while the glow is on. Each signal also names the agent's process, so the
// glow turns off as soon as you switch to the app it runs in (Terminal, the Claude app, an editor).
final class AgentGlow {
    static let shared = AgentGlow()

    static var enabled: Bool {
        get { Pref.bool("agentGlowOn", default: false) }
        set {
            Pref.set(newValue, "agentGlowOn")
            if newValue { AgentHook.claude.updateGlowHooks() } else { AgentHook.claude.removeGlowHooks() }
            shared.update()
        }
    }

    enum State: Equatable { case off, waiting, done }

    static let attentionFile = NSHomeDirectory() + "/Library/Caches/com.trackpadzones.glow-attention"
    static let resumeFile = NSHomeDirectory() + "/Library/Caches/com.trackpadzones.glow-resume"
    static let doneFile = NSHomeDirectory() + "/Library/Caches/com.trackpadzones.glow-done"
    static let doneSeconds = 120.0, waitingTimeout = 15 * 60.0

    private(set) var state = State.off
    private var waiting: [String: (since: Date, app: pid_t?)] = [:]   // agent sessions waiting for you
    private var doneUntil = Date.distantPast
    private var doneApp: pid_t?                 // the app the finished agent runs in, when known
    private var seen: [String: Date] = [:]      // the last change of each signal file that was acted on
    private var timer: Timer?
    private var windows: [NSWindow] = []

    func start() {
        // Only signals from now on count.
        for f in Self.watched { seen[f] = AgentHook.modified(f) }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.rebuild() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let app { self?.switched(to: app) }
        }
        if Self.enabled { AgentHook.claude.updateGlowHooks() }   // hooks from an older version are replaced
        update()
    }

    // Hides the glow until the next signal.
    func dismiss() {
        waiting = [:]; doneUntil = .distantPast
        show(.off)
    }

    // You switched to an app: the glow of agents running in it has done its job.
    private func switched(to app: NSRunningApplication) {
        guard state != .off else { return }
        waiting = waiting.filter { $0.value.app != app.processIdentifier }
        let finishedHere = doneApp.map { $0 == app.processIdentifier } ?? Self.agentApps.contains(app.bundleIdentifier ?? "")
        if finishedHere { doneUntil = .distantPast }
        show(Self.state(waiting: !waiting.isEmpty, doneUntil: doneUntil, now: Date()))
    }

    // Where agents that only say "done" (Codex, Gemini CLI) usually run.
    private static let agentApps: Set<String> = ["com.openai.codex", "com.anthropic.claudefordesktop", "com.apple.Terminal",
        "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "com.microsoft.VSCode",
        "com.todesktop.230313mxl4uef", "com.exafunction.windsurf", "dev.zed.Zed"]

    private static let watched = [attentionFile, resumeFile, doneFile, AgentHook.startFile, AgentHook.doneFile]

    private func update() {
        if Self.enabled {
            if timer == nil {
                for f in Self.watched { seen[f] = AgentHook.modified(f) }
                let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
                t.tolerance = 0.3
                RunLoop.main.add(t, forMode: .common)
                timer = t
            }
        } else {
            timer?.invalidate(); timer = nil
            dismiss()
        }
    }

    // A signal file changed since it was last acted on.
    private func changed(_ path: String) -> Bool {
        let m = AgentHook.modified(path)
        guard m > (seen[path] ?? .distantPast) else { return false }
        seen[path] = m
        return true
    }

    private func poll() {
        let now = Date()
        if changed(Self.attentionFile), let data = Self.read(Self.attentionFile) {
            let (body, pid) = Self.split(data)
            if let id = Self.attention(from: body) { waiting[id] = (now, pid.flatMap(Self.appPid)) }
        }
        if changed(Self.resumeFile), let data = Self.read(Self.resumeFile) {
            waiting[Self.sessionID(Self.split(data).body)] = nil
        }
        let glowDone = changed(Self.doneFile), plainDone = changed(AgentHook.doneFile)
        if glowDone, let data = Self.read(Self.doneFile) {
            let (body, pid) = Self.split(data)
            waiting[Self.sessionID(body)] = nil
            doneApp = pid.flatMap(Self.appPid)
            // No green when you're already looking at the app it finished in.
            let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
            doneUntil = doneApp != nil && doneApp == front ? .distantPast : now.addingTimeInterval(Self.doneSeconds)
        } else if plainDone {
            // Agents connected for Stay Awake (Codex, Gemini CLI) only say "done".
            doneApp = nil
            doneUntil = now.addingTimeInterval(Self.doneSeconds)
        }
        if changed(AgentHook.startFile) { doneUntil = .distantPast }   // a new task started
        if !waiting.isEmpty { waiting = waiting.filter { now.timeIntervalSince($0.value.since) < Self.waitingTimeout } }
        show(Self.state(waiting: !waiting.isEmpty, doneUntil: doneUntil, now: now))
    }

    // Waiting for you wins over a finished task.
    static func state(waiting: Bool, doneUntil: Date, now: Date) -> State {
        waiting ? .waiting : now < doneUntil ? .done : .off
    }

    private static func read(_ path: String) -> Data? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        return try? h.read(upToCount: 64_000)
    }

    // A signal is the hook's message followed by a last line with the agent's process number.
    static func split(_ data: Data) -> (body: Data, pid: pid_t?) {
        guard let nl = data.lastIndex(of: UInt8(ascii: "\n")),
              let pid = Int32(String(decoding: data[(nl + 1)...], as: UTF8.self).trimmingCharacters(in: .whitespaces)),
              pid > 1 else { return (data, nil) }
        return (data[..<nl], pid)
    }

    // The app a process runs under: its nearest parent that's a regular app with a Dock icon.
    static func appPid(_ pid: pid_t) -> pid_t? {
        var p = pid
        for _ in 0..<40 where p > 1 {
            if let app = NSRunningApplication(processIdentifier: p), app.activationPolicy == .regular { return p }
            var info = proc_bsdinfo()
            guard proc_pidinfo(p, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 else { return nil }
            p = pid_t(info.pbi_ppid)
        }
        return nil
    }

    static func sessionID(_ data: Data) -> String {
        String(decoding: data.prefix(200), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // The session that needs you, from an agent's hook message, or nil when the message isn't one that needs you
    // now (e.g. "waiting for your input" after a finished task, which the green glow already shows).
    static func attention(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let type = json["notification_type"] as? String ?? ""
        let message = (json["message"] as? String ?? "").lowercased()
        if ["idle_prompt", "auth_success"].contains(type) || message.contains("waiting for your input") { return nil }
        return json["session_id"] as? String ?? ""
    }

    // ---- drawing ----
    private func show(_ new: State) {
        guard new != state else { return }
        let old = state
        state = new
        if new == .off {
            let gone = windows
            windows = []
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = old == .done ? 1.5 : 0.3
                gone.forEach { $0.animator().alphaValue = 0 }
            }, completionHandler: { gone.forEach { $0.orderOut(nil) } })
            return
        }
        rebuild()
    }

    private func rebuild() {
        windows.forEach { $0.orderOut(nil) }
        windows = []
        guard state != .off else { return }
        let color: NSColor = state == .waiting ? NSColor(srgbRed: 1, green: 0.78, blue: 0.1, alpha: 1)
                                               : NSColor(srgbRed: 0.12, green: 0.85, blue: 0.35, alpha: 1)
        windows = Self.edges(color, pulse: state == .waiting)
    }

    // One see-through window per screen, faded in, with the glow along its edges.
    static func edges(_ color: NSColor, pulse: Bool, reach: CGFloat = 1) -> [NSWindow] {
        NSScreen.screens.map { screen in
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            w.ignoresMouseEvents = true
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.isReleasedWhenClosed = false
            w.contentView = GlowView(frame: NSRect(origin: .zero, size: screen.frame.size), color: color,
                                     pulse: pulse, reach: reach, scale: screen.backingScaleFactor)
            w.setFrame(screen.frame, display: false)
            w.alphaValue = 0
            w.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.4; w.animator().alphaValue = 1 }
            return w
        }
    }
}

// The color is strongest at the screen's edge and fades smoothly inward. It's the blurred shadow of a thick band
// drawn just outside the screen, so there's no hard line anywhere. The pulse runs in the system's animation
// server, so it costs this app nothing while it shows.
private final class GlowView: NSView {
    init(frame: NSRect, color: NSColor, pulse: Bool, reach: CGFloat, scale: CGFloat) {
        super.init(frame: frame)
        wantsLayer = true
        let root = CALayer()
        root.frame = bounds
        let band: CGFloat = 60   // drawn outside the screen, from the edge outward
        let path = CGPath(rect: bounds.insetBy(dx: -band / 2, dy: -band / 2), transform: nil)
        // a wide, faint fade reaching far in, and a narrower, stronger one near the edge
        for (radius, opacity) in [(50.0, 0.55), (16.0, 0.7)] as [(CGFloat, Float)] {
            let edge = CAShapeLayer()
            edge.frame = bounds
            edge.path = path
            edge.fillColor = nil
            edge.strokeColor = color.cgColor
            edge.lineWidth = band
            edge.shadowColor = color.cgColor
            edge.shadowRadius = radius * reach
            edge.shadowOpacity = opacity
            edge.shadowOffset = .zero
            edge.shouldRasterize = true          // drawn once, then only faded
            edge.rasterizationScale = scale
            root.addSublayer(edge)
        }
        if pulse {
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = 1.0; a.toValue = 0.35
            a.duration = 0.9
            a.autoreverses = true
            a.repeatCount = .infinity
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            root.add(a, forKey: "pulse")
        } else {
            root.opacity = 0.85
        }
        layer = root
    }

    required init?(coder: NSCoder) { nil }
}
