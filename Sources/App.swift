import AppKit
import CoreAudio
import ServiceManagement
import UniformTypeIdentifiers
import UserNotifications

@main
@MainActor
final class MeetingAudio: NSObject, NSApplicationDelegate, NSMenuDelegate,
    UNUserNotificationCenterDelegate
{
    static func main() {
        let app = NSApplication.shared
        let delegate = MeetingAudio()
        app.delegate = delegate
        app.run()
    }

    var statusItem: NSStatusItem!  // created once the app has finished launching
    var iconState = ""  // what the icon shows now, so it's only redrawn when that changes
    let settings = UserDefaults.standard

    var meetingApp: String?  // app recording right now, nil outside a meeting
    var micClosedSince: Date?  // when the mic closed, so a short gap doesn't end the meeting
    var switched = false  // output already switched for this meeting
    var previousOutputUID: String?  // output to go back to when the meeting ends

    var meetingOutputUID: String? {
        get { settings.string(forKey: "meetingOutputUID") }
        set { settings.set(newValue, forKey: "meetingOutputUID") }
    }

    var meetingOutputName: String? {
        get { settings.string(forKey: "meetingOutputName") }
        set { settings.set(newValue, forKey: "meetingOutputName") }
    }

    var paused: Bool {
        get { settings.bool(forKey: "paused") }
        set { settings.set(newValue, forKey: "paused") }
    }

    var notifyOnSwitch: Bool {
        get { settings.bool(forKey: "notifyOnSwitch") }
        set { settings.set(newValue, forKey: "notifyOnSwitch") }
    }

    var meetingApps: [MeetingApp] {
        get {
            guard let data = settings.data(forKey: "meetingApps"),
                let apps = try? PropertyListDecoder().decode([MeetingApp].self, from: data)
            else { return defaultMeetingApps }
            return apps
        }
        set { settings.set(try? PropertyListEncoder().encode(newValue), forKey: "meetingApps") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        settings.register(defaults: ["notifyOnSwitch": true])
        UNUserNotificationCenter.current().delegate = self
        if notifyOnSwitch { requestNotifications() }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.menu = NSMenu()
        statusItem.menu?.delegate = self
        updateIcon()
        Timer.scheduledTimer(
            timeInterval: 1, target: self, selector: #selector(check), userInfo: nil, repeats: true)
        note("Started, meeting output: \(meetingOutputName ?? "none picked")")
    }

    // Quitting mid-meeting still puts the previous output back
    func applicationWillTerminate(_ notification: Notification) {
        if meetingApp != nil { endMeeting() }
    }

    // Runs every second: starts or ends the meeting from what the mic is doing
    @objc func check() {
        if let app = meetingAppUsingMic(meetingApps) {
            if meetingApp == nil { note("\(app) started using the mic") }
            meetingApp = app
            micClosedSince = nil
            if !switched && !paused { switchToMeetingOutput() }
        } else if meetingApp != nil {
            let closedSince = micClosedSince ?? Date()
            micClosedSince = closedSince
            if Date().timeIntervalSince(closedSince) >= 3 { endMeeting() }
        }
        updateIcon()
    }

    // Falls back to the name: a USB device without a serial number gets a new UID on another port
    func meetingOutputID() -> AudioObjectID? {
        guard let meetingOutputUID else { return nil }
        let devices = outputDevices()
        return
            (devices.first { $0.uid == meetingOutputUID }
            ?? devices.first { $0.name == meetingOutputName })?.id
    }

    // Does nothing until the meeting output is connected, so a headset turned on mid-meeting still gets it
    func switchToMeetingOutput() {
        guard let meetingOutputUID, let meetingOutput = meetingOutputID() else { return }
        switched = true
        let current = defaultOutput()
        guard current != meetingOutput else { return }
        if previousOutputUID == nil { previousOutputUID = uid(of: current) }
        setDefaultOutput(meetingOutput)
        note("Output switched to \(meetingOutputName ?? meetingOutputUID)")
        sendNotification("Output switched to \(meetingOutputName ?? meetingOutputUID)")
    }

    // Goes back to the previous output, unless another one was picked by hand during the meeting
    func endMeeting() {
        note("\(meetingApp ?? "Meeting app") stopped using the mic")
        if let previousOutputUID, let previous = deviceID(uid: previousOutputUID) {
            let meetingOutput = meetingOutputID()
            if meetingOutput == nil || defaultOutput() == meetingOutput {
                setDefaultOutput(previous)
                note("Output switched back to \(name(of: previous) ?? previousOutputUID)")
                sendNotification(
                    "Output switched back to \(name(of: previous) ?? previousOutputUID)")
            }
        }
        meetingApp = nil
        micClosedSince = nil
        switched = false
        previousOutputUID = nil
    }

    // macOS asks once; after that it's on or off in System Settings > Notifications
    func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { granted, _ in
            if !granted { note("Notifications aren't allowed in System Settings") }
        }
    }

    func sendNotification(_ title: String) {
        guard notifyOnSwitch else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        ) { error in
            if let error { note("Notification failed: \(error.localizedDescription)") }
        }
    }

    // Shows the banner even while the app is active, like right after Add App…
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner]
    }

    // Full white in a meeting, dimmed otherwise, and dimmed with a slash while paused
    func updateIcon() {
        let symbol = paused ? "headphones.slash" : "headphones"
        let alpha: CGFloat = meetingApp != nil && !paused ? 1 : 0.5
        guard "\(symbol) \(alpha)" != iconState else { return }
        iconState = "\(symbol) \(alpha)"
        statusItem.button?.image = NSImage(
            systemSymbolName: symbol, accessibilityDescription: "Meeting Audio")
        statusItem.button?.alphaValue = alpha
    }

    func statusText() -> String {
        if paused { return "Paused" }
        guard let meetingOutputUID else { return "Pick a device under Meeting Audio" }
        let outputName = meetingOutputName ?? meetingOutputUID
        guard let meetingApp else { return "Waiting for a meeting" }
        if meetingOutputID() == nil {
            return "\(meetingApp) is using the mic, \(outputName) not connected"
        }
        return "\(meetingApp) is using the mic, output on \(outputName)"
    }

    // The menu is rebuilt each time it opens, so the device list is always current
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(withTitle: statusText(), action: nil, keyEquivalent: "")
        menu.addItem(.separator())

        // Both lists are A to Z; the picked device stays listed when it isn't connected
        let outputs = NSMenu()
        let current = meetingOutputID()
        var entries = outputDevices().map {
            (title: $0.name, uid: $0.uid, picked: $0.id == current, connected: true)
        }
        if let meetingOutputUID, current == nil {
            entries.append(
                (
                    title: "\(meetingOutputName ?? meetingOutputUID) (not connected)",
                    uid: meetingOutputUID, picked: true, connected: false
                ))
        }
        for entry in entries.sorted(by: {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }) {
            let item = outputs.addItem(
                withTitle: entry.title, action: entry.connected ? #selector(pickOutput(_:)) : nil,
                keyEquivalent: "")
            item.target = self
            item.representedObject = entry.uid
            item.state = entry.picked ? .on : .off
        }
        menu.addItem(withTitle: "Meeting Audio", action: nil, keyEquivalent: "").submenu = outputs

        let apps = NSMenu()
        for (index, app) in meetingApps.enumerated().sorted(by: {
            $0.element.name.localizedStandardCompare($1.element.name) == .orderedAscending
        }) {
            let item = apps.addItem(
                withTitle: app.name, action: #selector(toggleApp(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.state = app.on ? .on : .off
        }
        apps.addItem(.separator())
        apps.addItem(withTitle: "Add App…", action: #selector(pickApp), keyEquivalent: "").target =
            self
        menu.addItem(withTitle: "Meeting Apps", action: nil, keyEquivalent: "").submenu = apps

        menu.addItem(.separator())
        let pause = menu.addItem(
            withTitle: "Pause", action: #selector(togglePause), keyEquivalent: "")
        pause.target = self
        pause.state = paused ? .on : .off
        let notify = menu.addItem(
            withTitle: "Notify When Switching", action: #selector(toggleNotifications),
            keyEquivalent: "")
        notify.target = self
        notify.state = notifyOnSwitch ? .on : .off
        let login = menu.addItem(
            withTitle: "Open at Login", action: #selector(toggleOpenAtLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        menu.addItem(
            withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc func pickOutput(_ item: NSMenuItem) {
        meetingOutputUID = item.representedObject as? String
        meetingOutputName = item.title
        switched = false  // applies right away if a meeting is on
        note("Meeting output set to \(item.title)")
    }

    @objc func toggleApp(_ item: NSMenuItem) {
        meetingApps[item.tag].on.toggle()
        note("\(item.title) turned \(meetingApps[item.tag].on ? "on" : "off")")
    }

    @objc func pickApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        NSApp.activate()  // a menu bar app's panel opens behind other windows otherwise
        if panel.runModal() == .OK, let url = panel.url { addApp(url) }
    }

    // Adding an app already in the list turns it back on
    func addApp(_ url: URL) {
        if let index = meetingApps.firstIndex(where: { $0.path == url.path }) {
            meetingApps[index].on = true
        } else {
            meetingApps.append(
                MeetingApp(name: url.deletingPathExtension().lastPathComponent, path: url.path))
        }
        note("\(url.deletingPathExtension().lastPathComponent) added to the meeting apps")
    }

    @objc func togglePause() {
        paused.toggle()
        updateIcon()
    }

    @objc func toggleNotifications() {
        notifyOnSwitch.toggle()
        if notifyOnSwitch { requestNotifications() }
    }

    @objc func toggleOpenAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            note("Open at Login failed: \(error.localizedDescription)")
        }
    }
}
