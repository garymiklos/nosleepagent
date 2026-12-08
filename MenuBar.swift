import Cocoa

// NoSleepAgent menu bar indicator.
//
// Shows, at a glance, whether the Mac is currently being kept awake — i.e.
// whether it's safe to close the lid without killing a running agent. It reads
// ground truth from `pmset -g` (the SleepDisabled flag the daemon toggles), so
// it reflects the real system state, not just our intent. Runs as a user
// LaunchAgent; no Dock icon.
//
// Usage: nosleep-menubar <ctl.sh path> <enabled-flag path>

let ctlPath     = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ""
let enabledPath = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : ""

// True when system sleep is disabled — the lid can be closed safely.
func sleepDisabled() -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    p.arguments = ["-g"]
    let pipe = Pipe()
    p.standardOutput = pipe
    do { try p.run() } catch { return false }
    p.waitUntilExit()
    let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(),
                     encoding: .utf8) ?? ""
    for line in out.split(separator: "\n") where line.contains("SleepDisabled") {
        let toks = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
        if let i = toks.firstIndex(of: "SleepDisabled"), i + 1 < toks.count {
            return toks[i + 1] == "1"
        }
    }
    return false
}

// The master switch (`/nosleep on|off`). Missing/anything-but-0 means enabled.
func isEnabled() -> Bool {
    let v = (try? String(contentsOfFile: enabledPath, encoding: .utf8))?
        .trimmingCharacters(in: .whitespacesAndNewlines)
    return v != "0"
}

func runCtl(_ arg: String) {
    guard !ctlPath.isEmpty else { return }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/bash")
    p.arguments = [ctlPath, arg]
    // Wait (it's a one-line write) so the toggle title reflects the new switch.
    do { try p.run() } catch { return }
    p.waitUntilExit()
}

class AppDelegate: NSObject, NSApplicationDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let header = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let toggle = NSMenuItem(title: "", action: #selector(toggleSwitch), keyEquivalent: "")

    func applicationDidFinishLaunching(_ note: Notification) {
        let menu = NSMenu()
        header.isEnabled = false
        toggle.target = self
        menu.addItem(header)
        menu.addItem(.separator())
        menu.addItem(toggle)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApp.terminate(_:)),
                                keyEquivalent: "q"))
        item.menu = menu
        refresh()
        // The daemon only changes state every ~30s (or within ~2s of a user
        // toggle, which we follow closely), so a relaxed poll keeps the icon fresh
        // enough without spawning pmset constantly.
        Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in self.refresh() }
    }

    @objc func toggleSwitch() {
        runCtl(isEnabled() ? "off" : "on")
        refresh()
        // The daemon applies the switch within ~2s; follow it until it does.
        for delay in [1.0, 2.0, 3.0, 5.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.refresh() }
        }
    }

    func refresh() {
        let awake = sleepDisabled()
        let img = NSImage(systemSymbolName: awake ? "bolt.fill" : "moon.zzz.fill",
                          accessibilityDescription: awake ? "Awake" : "Can sleep")
        img?.isTemplate = true
        item.button?.image = img
        header.title = awake ? "Awake — safe to close the lid"
                             : "Will sleep if you close the lid"
        toggle.title = isEnabled() ? "Pause keep-awake" : "Resume keep-awake"
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
let delegate = AppDelegate()
app.delegate = delegate
app.run()
