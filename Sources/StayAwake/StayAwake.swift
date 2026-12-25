import Foundation

// Stay awake, even with the lid closed, for a chosen time.
// macOS only allows this system-wide (`pmset disablesleep`), which needs an admin password. A small root helper
// is started once (one password per app launch) and then just follows the time written in a flag file: sleep is
// turned off while that time is in the future and back on when it has passed or is 0. It stops, turning sleep back
// on, when the app quits or the battery drops below 20%. The flag is the user's own file, so changing the time or
// turning it off never needs a password; the helper only ever reads it as a number. It touches a heartbeat file
// every few seconds, so the app knows whether it's really running.
enum StayAwake {
    static let flag = NSHomeDirectory() + "/Library/Caches/com.trackpadzones.lid-awake"
    // Written by the root helper, so it lives in a folder only root can write to (never one this user controls).
    static let heartbeat = "/private/var/run/com.trackpadzones.lid-awake-\(getuid())"
    static let durations: [(short: String, minutes: Int)] = [("15m", 15), ("30m", 30), ("1h", 60), ("2h", 120), ("3h", 180)]

    // Turning the switch on without picking a time keeps the Mac awake until it's turned off (or the battery gets
    // low, or the app quits). The helper only understands an end time, so that's an end time 100 years away.
    static let untilTurnedOff = 100 * 365 * 24 * 60

    // True while it's on with no time limit.
    static var isEndless: Bool { until.map { $0.timeIntervalSinceNow > 365 * 24 * 3600 } ?? false }

    // The last time picked in the menu.
    static var chosenMinutes: Int {
        get {
            let saved = (Pref.d.object(forKey: "awakeMinutes") as? Int) ?? 60
            return durations.contains { $0.minutes == saved } ? saved : 60
        }
        set { Pref.set(newValue, "awakeMinutes") }
    }

    static func start() {
        try? FileManager.default.removeItem(atPath: flag)  // a helper from an earlier run is tied to that run
    }

    private static var asking = false  // a password prompt is open: don't open another one
    private static let job = "com.trackpadzones.lid-awake.\(getuid())"
    private static var started = false  // the helper was started this launch: never ask for the password again

    // The helper touches the heartbeat every 5 seconds while it runs.
    private static var helperRunning: Bool {
        guard let date = (try? FileManager.default.attributesOfItem(atPath: heartbeat))?[.modificationDate] as? Date else { return false }
        return Date().timeIntervalSince(date) < 20
    }

    // When it turns off, if the Mac is being kept awake.
    static var until: Date? {
        guard let text = try? String(contentsOfFile: flag, encoding: .utf8),
              let end = TimeInterval(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        let date = Date(timeIntervalSince1970: end)
        return date > Date() ? date : nil
    }

    static var isOn: Bool {
        // `pmset -g` lists "SleepDisabled 1" while sleep is turned off system-wide.
        output("/usr/bin/pmset", ["-g"]).split(separator: "\n")
            .contains { $0.contains("SleepDisabled") && $0.hasSuffix("1") }
    }

    static func endDate(minutes: Int) -> Date { Date(timeIntervalSince1970: Double(Int(Date().timeIntervalSince1970) + minutes * 60)) }

    static func turnOn(minutes: Int, done: @escaping (Bool) -> Void = { _ in }) {
        let running = helperRunning
        let end = String(Int(endDate(minutes: minutes).timeIntervalSince1970))
        try? end.write(toFile: flag, atomically: true, encoding: .utf8)
        if running || asking || started { done(true) } else { startHelper(done) }  // a running helper picks up the new time
    }

    // From Quick Actions or a shortcut: minutes, or nil to turn it off.
    static func command(_ minutes: Int?) {
        guard let minutes else {
            turnOff(); AutoAwake.shared.userTurnedOffStayAwake(); HUD.show("Stay Awake off"); MenuBar.shared.refreshIcon(); return
        }
        AutoAwake.shared.userChoseTimer()
        turnOn(minutes: minutes) { ok in
            HUD.show(ok ? (minutes == untilTurnedOff ? "Staying awake" : "Staying awake for \(minutes) minutes") : "Stay Awake wasn't turned on", red: !ok)
            MenuBar.shared.refreshIcon()
        }
    }

    static func turnOff() {
        // "0" means off. The file stays, so a helper still waiting on its password starts up idle instead of quitting.
        try? "0".write(toFile: flag, atomically: true, encoding: .utf8)
        if !helperRunning && !asking && isOn {
            admin("/usr/bin/pmset -a disablesleep 0") { _ in }  // left on with no helper to undo it
        }
    }

    private static func startHelper(_ done: @escaping (Bool) -> Void) {
        // The flag path goes into a root shell command, so only plain ASCII path characters are allowed.
        guard flag.unicodeScalars.allSatisfy({ $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "/._-".unicodeScalars.contains($0)) }) else {
            print("stay awake: unsupported home folder path"); done(false); return
        }
        // The flag's contents are only ever compared as a number with [ ], so a bad value just means "off".
        // W remembers whether sleep is off. When it goes back on and the lid is already closed, the Mac sleeps now
        // (macOS only sleeps a closed Mac at the moment the lid closes), unless an external display keeps it awake.
        let lidSleep = "/bin/sleep 3; C=$(/usr/sbin/ioreg -r -k AppleClamshellState -d 1); "
            + "echo \"$C\" | /usr/bin/grep -q AppleClamshellState....Yes && "
            + "echo \"$C\" | /usr/bin/grep -q AppleClamshellCausesSleep....Yes && /usr/bin/pmset sleepnow"
        // It lives as long as the app does (one password per launch), even while nothing needs it, and treats a
        // battery under 20% as "off" instead of quitting, so it never has to be started (and asked for) again.
        let helper = "set -f; W=0; while /bin/kill -0 \(getpid()) 2>/dev/null; do /usr/bin/touch \(heartbeat); L=100; "
            + "if /usr/bin/pmset -g batt | /usr/bin/grep -q discharging; then "
            + "L=$(/usr/bin/pmset -g batt | /usr/bin/grep -o [0-9]*% | /usr/bin/tr -d %); fi; "
            + "if [ ${L:-100} -ge 20 ] 2>/dev/null && [ -f \(flag) ] && [ ! -L \(flag) ] "
            + "&& [ \"$(/bin/date +%s)\" -lt \"$(/usr/bin/head -c 20 \(flag) 2>/dev/null)\" ] 2>/dev/null; then "
            + "[ $W = 0 ] && /usr/bin/pmset -a disablesleep 1; W=1; "
            + "elif [ $W = 1 ]; then /usr/bin/pmset -a disablesleep 0; W=0; \(lidSleep); fi; "
            + "/bin/sleep 5; done; /usr/bin/pmset -a disablesleep 0; /bin/rm -f \(heartbeat); "
            + "if [ $W = 1 ]; then \(lidSleep); fi; /bin/launchctl remove \(job)"
        // A background process started straight from the password-approved command is ended along with it, so the
        // helper runs as a launchd job instead (it removes itself when the app quits).
        asking = true
        admin("/bin/launchctl remove \(job) 2>/dev/null; /bin/launchctl submit -l \(job) -o /dev/null -e /dev/null -- /bin/sh -c '\(helper)'") { ok in
            asking = false
            started = ok
            if ok {
                DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
                    if !helperRunning { print("stay awake: the helper didn't start") }
                }
            }
            if !ok { try? "0".write(toFile: flag, atomically: true, encoding: .utf8) }
            done(ok)
        }
    }

    // Runs a fixed command as root after macOS asks for an admin password.
    private static func admin(_ command: String, done: @escaping (Bool) -> Void) {
        let quoted = command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", "do shell script \"\(quoted)\" with administrator privileges"]
        p.terminationHandler = { p in
            let ok = p.terminationStatus == 0
            DispatchQueue.main.async { done(ok) }
        }
        do { try p.run() } catch { done(false) }
    }

    private static func output(_ path: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        guard (try? p.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
