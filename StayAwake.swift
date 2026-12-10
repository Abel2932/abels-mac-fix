import Foundation

// Stay awake, even with the lid closed, for a chosen time.
// macOS only allows this system-wide (`pmset disablesleep`), which needs an admin password. A small root helper
// keeps it on only while the flag file exists, the time written in it hasn't passed, this app is running and the
// battery is above 20%; then it turns sleep back on. The flag is the user's own file, so changing the time or
// turning it off never needs a password.
enum StayAwake {
    static let flag = NSHomeDirectory() + "/Library/Caches/com.trackpadzones.lid-awake"
    static let durations: [(short: String, minutes: Int)] = [("15m", 15), ("30m", 30), ("1h", 60), ("2h", 120), ("3h", 180)]

    // The time picked in the menu, used when the switch is turned on.
    static var chosenMinutes: Int {
        get { (Pref.d.object(forKey: "awakeMinutes") as? Int) ?? 60 }
        set { Pref.set(newValue, "awakeMinutes") }
    }

    static func start() {
        try? FileManager.default.removeItem(atPath: flag)  // a helper from an earlier run is tied to that run
    }

    // When it turns off, if our helper is keeping the Mac awake.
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

    static func turnOn(minutes: Int, done: @escaping (Bool) -> Void = { _ in }) {
        let helperRunning = until != nil  // the helper deletes the flag when it stops
        let end = String(Int(Date().timeIntervalSince1970) + minutes * 60)
        try? end.write(toFile: flag, atomically: true, encoding: .utf8)
        if helperRunning { done(true) } else { startHelper(done) }  // a running helper picks up the new time
    }

    static func turnOff() {
        if FileManager.default.fileExists(atPath: flag) {
            try? FileManager.default.removeItem(atPath: flag)  // the helper turns sleep back on within 15 s
        } else if isOn {
            admin("/usr/bin/pmset -a disablesleep 0") { _ in }  // left on from before (no helper running)
        }
    }

    private static func startHelper(_ done: @escaping (Bool) -> Void) {
        // The flag path goes into a root shell command, so only plain ASCII path characters are allowed.
        guard flag.unicodeScalars.allSatisfy({ $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "/._-".unicodeScalars.contains($0)) }) else {
            print("stay awake: unsupported home folder path"); done(false); return
        }
        // The flag's contents are only ever compared as a number with [ ], so a bad value just ends the loop.
        let helper = "set -f; while [ -f \(flag) ] && /bin/kill -0 \(getpid()) 2>/dev/null "
            + "&& [ \"$(/bin/date +%s)\" -lt \"$(/bin/cat \(flag))\" ] 2>/dev/null; do "
            + "if /usr/bin/pmset -g batt | /usr/bin/grep -q discharging; then "
            + "L=$(/usr/bin/pmset -g batt | /usr/bin/grep -o [0-9]*% | /usr/bin/tr -d %); [ ${L:-100} -lt 20 ] && break; fi; "
            + "/bin/sleep 15; done; /usr/bin/pmset -a disablesleep 0; /bin/rm -f \(flag); "
            // macOS only sleeps a closed Mac when the lid is closed, so if it's already shut, sleep now
            // (unless an external display keeps it awake as usual).
            + "/bin/sleep 3; C=$(/usr/sbin/ioreg -r -k AppleClamshellState -d 1); "
            + "echo \"$C\" | /usr/bin/grep -q AppleClamshellState....Yes && "
            + "echo \"$C\" | /usr/bin/grep -q AppleClamshellCausesSleep....Yes && /usr/bin/pmset sleepnow"
        admin("/usr/bin/pmset -a disablesleep 1; /usr/bin/nohup /bin/sh -c '\(helper)' >/dev/null 2>&1 &") { ok in
            if !ok { try? FileManager.default.removeItem(atPath: flag) }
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
