import AppKit
import CoreAudio

/// Notices when an app is using the microphone: a call in WhatsApp, FaceTime (iPhone calls too),
/// Zoom, Teams, Discord, Telegram, Slack, a Meet tab in the browser… The closed notch then shows
/// that app and how long the call has lasted. No permission needed: macOS says which process
/// is recording (macOS 14.2 and later); before that, Halo sees the mic is on and guesses the app.
@MainActor
final class CallMonitor: ObservableObject {
    struct Call: Equatable {
        let bundleID: String
        let name: String
        let icon: NSImage?
        let since: Date

        static func == (a: Call, b: Call) -> Bool { a.bundleID == b.bundleID && a.since == b.since }
    }

    @Published private(set) var call: Call?
    var isEnabled = true {
        didSet { if !isEnabled { call = nil } }
    }
    /// Halo's own mic test, which isn't a call.
    var isOwnMeterRunning: () -> Bool = { false }

    private var timer: Timer?
    private var misses = 0

    /// Apps whose mic use means a call (preferred when several apps listen at once).
    private static let callApps: [String] = [
        "com.apple.FaceTime", "net.whatsapp.WhatsApp", "desktop.WhatsApp", "us.zoom.xos",
        "com.microsoft.teams2", "com.microsoft.teams", "com.hnc.Discord", "ru.keepcoder.Telegram",
        "org.telegram.desktop", "com.tinyspeck.slackmacgap", "com.skype.skype", "Cisco-Systems.Spark",
        "org.whispersystems.signal-desktop", "com.facebook.archon", "com.viber.osx", "com.google.Chrome",
        "com.apple.Safari", "company.thebrowser.Browser", "com.microsoft.edgemac", "org.mozilla.firefox",
        "com.brave.Browser", "com.operasoftware.Opera",
    ]

    init() {
        let t = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func poll() {
        guard isEnabled, let app = Self.appUsingMicrophone(ownMeter: isOwnMeterRunning()) else {
            // A short gap (muting, a device switch) doesn't end the call.
            misses += 1
            if misses >= 3 { call = nil }
            return
        }
        misses = 0
        if call?.bundleID == app.bundleID { return }
        call = Call(bundleID: app.bundleID, name: app.name, icon: app.icon, since: Date())
    }

    private struct App {
        let bundleID: String
        let name: String
        let icon: NSImage?
    }

    private static func appUsingMicrophone(ownMeter: Bool) -> App? {
        if #available(macOS 14.2, *) {
            let apps = processesUsingInput().compactMap(app(for:))
            return apps.first { callApps.contains($0.bundleID) } ?? apps.first
        }
        guard !ownMeter, defaultInputIsRunning() else { return nil }
        // Before macOS 14.2: the mic is on, but macOS doesn't say who. The front call app, or any running one.
        let running = NSWorkspace.shared.runningApplications
        let front = NSWorkspace.shared.frontmostApplication
        let pick = [front].compactMap { $0 }.first { callApps.contains($0.bundleIdentifier ?? "") }
            ?? running.first { callApps.prefix(15).contains($0.bundleIdentifier ?? "") }
        if let pick, let id = pick.bundleIdentifier {
            return App(bundleID: id, name: pick.localizedName ?? id, icon: pick.icon)
        }
        return App(bundleID: "microphone", name: "Microphone", icon: nil)
    }

    private static func app(for process: (pid: pid_t, bundleID: String)) -> App? {
        if process.pid == getpid() { return nil } // Halo's own mic meter.
        // iPhone calls on the Mac run in system daemons: show them as FaceTime.
        let id = process.bundleID.lowercased()
        if id.contains("avconference") || id.contains("callservices") || id.contains("telephony") {
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.FaceTime")
            return App(bundleID: "com.apple.FaceTime", name: "FaceTime", icon: url.map { NSWorkspace.shared.icon(forFile: $0.path) })
        }
        guard let running = AppIdentity.app(pid: process.pid, bundleID: process.bundleID),
              let bundleID = running.bundleIdentifier else { return nil } // Siri, dictation and other system listeners.
        return App(bundleID: bundleID, name: running.localizedName ?? bundleID, icon: running.icon)
    }

    // MARK: CoreAudio

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ fallback: T) -> T {
        var addr = address(selector)
        var value = fallback
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &addr, 0, nil, &size, &value) == noErr ? value : fallback
    }

    @available(macOS 14.2, *)
    private static func processesUsingInput() -> [(pid: pid_t, bundleID: String)] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var addr = address(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            guard read(id, kAudioProcessPropertyIsRunningInput, UInt32(0)) != 0 else { return nil }
            let pid: pid_t = read(id, kAudioProcessPropertyPID, pid_t(0))
            var bundleAddr = address(kAudioProcessPropertyBundleID)
            var name: Unmanaged<CFString>?
            var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            let status = AudioObjectGetPropertyData(id, &bundleAddr, 0, nil, &nameSize, &name)
            let bundleID = status == noErr ? (name?.takeRetainedValue() as String?) ?? "" : ""
            return (pid, bundleID)
        }
    }

    private static func defaultInputIsRunning() -> Bool {
        let device: AudioDeviceID = read(AudioObjectID(kAudioObjectSystemObject),
                                         kAudioHardwarePropertyDefaultInputDevice, AudioDeviceID(0))
        guard device != 0 else { return false }
        return read(device, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)) != 0
    }
}
