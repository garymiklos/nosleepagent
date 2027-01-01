import Cocoa
import IOKit.ps

// ctl.sh resolves the same mode, timer and activity window as the daemon.
// Keep the observed pmset value separate so a pending change never looks active.
struct Snapshot {
    let mode: String
    let expiry: TimeInterval
    let desired: Bool
    let disabled: Bool?
    let activity: TimeInterval

    init?(_ output: String) {
        let fields = output.split(whereSeparator: { $0.isWhitespace })
        guard fields.count == 5, let expiry = Double(fields[1]),
              let activity = Double(fields[4]) else { return nil }
        mode = String(fields[0])
        self.expiry = expiry
        desired = fields[2] == "1"
        disabled = fields[3] == "unknown" ? nil : fields[3] == "1"
        self.activity = activity
    }

    var detail: String {
        if mode == "auto" {
            guard desired else { return "Automatic · No recent activity" }
            let age = Int(Date().timeIntervalSince1970 - activity)
            let when = age < 60 ? "just now" : "\(age / 60) min ago"
            return "Automatic · Agent active \(when)"
        }
        let name = mode == "awake" ? "Keep Awake" : "Paused"
        guard expiry > 0 else { return "\(name) · Until changed" }
        let end = Date(timeIntervalSince1970: expiry)
        let style: DateFormatter.Style = Calendar.current.isDateInToday(end) ? .none : .short
        let time = DateFormatter.localizedString(from: end, dateStyle: style, timeStyle: .short)
        let minutes = max(1, Int(ceil(end.timeIntervalSinceNow / 60)))
        let left = minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m"
        return "\(name) · \(left) left · Automatic at \(time)"
    }
}

func runControl(_ path: String, _ arguments: [String]) -> String? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/bash")
    process.arguments = [path] + arguments
    let pipe = Pipe()
    process.standardOutput = pipe
    do { try process.run() } catch { return nil }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { return nil }
    return String(data: data, encoding: .utf8)
}

func onBattery() -> Bool {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
    else { return false }
    return source as String == kIOPSBatteryPowerValue
}

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let statusRow = NSMenuItem()
    let header = NSTextField(labelWithString: "Checking system sleep…")
    let detail = NSTextField(labelWithString: "")
    let notice = NSTextField(labelWithString: "")
    let badge = NSImageView()
    let worker = DispatchQueue(label: "NoSleepAgent.control")
    let ctlPath = CommandLine.arguments[1]
    var modes: [String: NSMenuItem] = [:]
    var refreshing = false
    var pendingSince: Date?

    func choice(_ title: String, _ arguments: [String]) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: #selector(selectMode), keyEquivalent: "")
        entry.target = self
        entry.representedObject = arguments
        return entry
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        header.font = .systemFont(ofSize: 14, weight: .semibold)
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = .secondaryLabelColor
        notice.font = .systemFont(ofSize: 12)
        notice.textColor = .secondaryLabelColor
        badge.wantsLayer = true
        badge.layer?.cornerRadius = 16
        badge.symbolConfiguration = .init(pointSize: 16, weight: .medium)
        statusRow.isEnabled = false
        updateHeader("clock", color: .systemGray)
        menu.addItem(statusRow)
        menu.addItem(.separator())
        for (mode, title, symbol) in [("auto", "Automatic", "wand.and.stars"),
                                      ("awake", "Keep Awake", "bolt.fill"),
                                      ("pause", "Pause", "pause.circle")] {
            let row = choice(title, [mode])
            row.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            row.toolTip = mode == "auto" ? "Stay awake for ten minutes after agent activity"
                : mode == "awake" ? "Stay awake until you change modes"
                : "Allow normal sleep even while agents are active"
            modes[mode] = row
            menu.addItem(row)
        }
        menu.addItem(.separator())
        for (mode, title) in [("awake", "Keep Awake For"), ("pause", "Pause For")] {
            let row = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: title)
            for (duration, label) in [("15m", "15 Minutes"), ("30m", "30 Minutes"),
                                      ("1h", "1 Hour"), ("2h", "2 Hours"),
                                      ("4h", "4 Hours"), ("8h", "8 Hours"), ("24h", "24 Hours")] {
                submenu.addItem(choice(label, [mode, duration]))
            }
            row.submenu = submenu
            modes[mode + "-timed"] = row
            menu.addItem(row)
        }
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Menu Bar", action: #selector(NSApp.terminate(_:)),
                              keyEquivalent: "q")
        quit.toolTip = "The daemon keeps running. Reopen the menu with ./ctl.sh menu."
        menu.addItem(quit)
        item.menu = menu
        refresh()
        let timer = Timer(timeInterval: 10, repeats: true) { _ in self.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wake),
            name: NSWorkspace.didWakeNotification, object: nil)
    }

    @objc func wake() { refresh() }
    func menuWillOpen(_ menu: NSMenu) { refresh() }

    @objc func selectMode(_ sender: NSMenuItem) {
        guard let args = sender.representedObject as? [String] else { return }
        worker.async {
            let success = runControl(self.ctlPath, args) != nil
            DispatchQueue.main.async {
                if !success {
                    let alert = NSAlert()
                    alert.messageText = "Couldn’t change NoSleepAgent mode"
                    alert.informativeText = "Check that the project and ~/.nosleepagent are accessible."
                    alert.runModal()
                }
                self.pendingSince = nil
                self.refresh()
                for delay in [1.0, 2.5, 5.0] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.refresh() }
                }
            }
        }
    }

    func refresh() {
        guard !refreshing else { return }
        refreshing = true
        worker.async {
            let state = runControl(self.ctlPath, ["snapshot"]).flatMap(Snapshot.init)
            DispatchQueue.main.async {
                self.refreshing = false
                self.render(state)
            }
        }
    }

    // A native menu view keeps status text legible in light and dark mode.
    func updateHeader(_ symbol: String, color: NSColor) {
        let text = [header.stringValue, detail.stringValue, notice.isHidden ? "" : notice.stringValue]
            .filter { !$0.isEmpty }.joined(separator: "\n")
        let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: text)
        icon?.isTemplate = true
        item.button?.image = icon
        item.button?.toolTip = text
        badge.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        badge.contentTintColor = color
        badge.layer?.backgroundColor = color.withAlphaComponent(0.15).cgColor

        let lines = notice.isHidden || notice.stringValue.isEmpty ? [header, detail] : [header, detail, notice]
        let view = statusRow.view ?? NSView()
        view.frame.size = NSSize(width: max(256, 72 + lines.map { $0.fittingSize.width }.max()!),
                                 height: lines.count == 2 ? 52 : 70)
        badge.frame = NSRect(x: 14, y: view.frame.height - 42, width: 32, height: 32)
        if statusRow.view == nil {
            for child in [badge, header, detail, notice] { view.addSubview(child) }
            statusRow.view = view
        }
        for (index, line) in lines.enumerated() {
            line.sizeToFit()
            line.frame.origin = NSPoint(x: 54, y: view.frame.height - CGFloat(25 + index * 18))
        }
    }

    func render(_ state: Snapshot?) {
        let selected = state.map { $0.expiry > 0 ? $0.mode + "-timed" : $0.mode }
        for (mode, row) in modes { row.state = mode == selected ? .on : .off }
        detail.stringValue = state?.detail ?? "Check your installation"
        notice.isHidden = true
        guard let state = state, let disabled = state.disabled else {
            header.stringValue = "System sleep status unavailable"
            updateHeader("exclamationmark.triangle.fill", color: .systemOrange)
            return
        }
        header.stringValue = disabled ? "System sleep disabled" : "System sleep allowed"
        var symbol = disabled ? (state.mode == "awake" ? "bolt.circle.fill" : "bolt.fill")
                              : (state.mode == "pause" ? "pause.circle.fill" : "moon.zzz.fill")
        if disabled != state.desired {
            let start = pendingSince ?? Date()
            pendingSince = start
            let delayed = Date().timeIntervalSince(start) >= 5
            symbol = delayed ? "exclamationmark.triangle.fill" : "clock"
            notice.stringValue = delayed ? "Mode hasn’t applied · Check the daemon" : "Applying change…"
            notice.isHidden = false
        } else {
            pendingSince = nil
            if disabled && onBattery() {
                notice.stringValue = "On battery · Plug in for long runs"
                notice.isHidden = false
            }
        }
        let color: NSColor = disabled != state.desired ? .systemOrange : disabled ? .systemGreen : .systemBlue
        updateHeader(symbol, color: color)
    }
}

guard CommandLine.arguments.count > 1 else {
    fputs("Usage: nosleep-menubar <ctl.sh path>\n", stderr)
    exit(2)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
