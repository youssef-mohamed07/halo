import AppKit
import Foundation

/// Runs Halo's Now Playing reader (Helpers/NowPlaying) inside /usr/bin/perl and talks to it.
///
/// Since macOS 15.4 only Apple's programs may read what the system is playing; perl is one,
/// and it can load the reader. That gives Halo every app that shows in Control Center's
/// Now Playing: Music, Spotify, browsers (YouTube, Netflix, SoundCloud…), Podcasts, TV,
/// VLC, IINA, QuickTime and the rest. Lines come back as JSON; commands go in as text.
@MainActor
final class NowPlayingHelper {
    /// Each message from the reader, on the main thread.
    var onMessage: (([String: Any]) -> Void)?
    /// The reader can't run here (no perl, no library, or it keeps failing).
    var onUnavailable: (() -> Void)?

    private(set) var isRunning = false
    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var failures = 0
    private var startedAt = Date()

    private static let perl = "/usr/bin/perl"
    private static let loader = """
        use DynaLoader; my $l = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error(); \
        my $s = DynaLoader::dl_find_symbol($l, "halo_now_playing") or die DynaLoader::dl_error(); \
        &{DynaLoader::dl_install_xsub("main::halo", $s)}();
        """

    func start() {
        guard FileManager.default.isExecutableFile(atPath: Self.perl), let library = Self.installedLibrary() else {
            onUnavailable?()
            return
        }
        // Writing to a reader that just quit must not take Halo down with it.
        signal(SIGPIPE, SIG_IGN)

        let p = Process()
        p.executableURL = URL(fileURLWithPath: Self.perl)
        p.arguments = ["-e", Self.loader, library.path]
        let output = Pipe(), commands = Pipe()
        p.standardOutput = output
        p.standardInput = commands
        p.standardError = FileHandle.nullDevice
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.receive(data) }
            }
        }
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.stopped() }
            }
        }
        do {
            try p.run()
        } catch {
            onUnavailable?()
            return
        }
        process = p
        input = commands.fileHandleForWriting
        startedAt = Date()
        isRunning = true
    }

    func send(_ command: String) {
        guard isRunning, let data = (command + "\n").data(using: .utf8) else { return }
        try? input?.write(contentsOf: data)
    }

    private func receive(_ data: Data) {
        guard !data.isEmpty else { return }
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            if let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any] {
                if message["error"] != nil {
                    failures = 99
                    process?.terminate()
                    continue
                }
                onMessage?(message)
            }
        }
    }

    private func stopped() {
        isRunning = false
        process = nil
        input = nil
        buffer.removeAll()
        // Quit after a long run (sleep, a system update): start again. Failing right away: give up after a few tries.
        if Date().timeIntervalSince(startedAt) > 30 { failures = 0 } else { failures += 1 }
        guard failures < 3 else {
            onUnavailable?()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(failures) * 2) { [weak self] in
            MainActor.assumeIsolated { self?.start() }
        }
    }

    /// The reader library, copied out of the app into Application Support. A copy Halo writes
    /// itself carries no download quarantine, so perl may load it even when Halo came from a zip.
    private static func installedLibrary() -> URL? {
        guard let bundled = Bundle.main.url(forResource: "libHaloNowPlaying", withExtension: "dylib"),
              let bytes = try? Data(contentsOf: bundled),
              let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        let folder = support.appendingPathComponent("Halo", isDirectory: true)
        let target = folder.appendingPathComponent("libHaloNowPlaying.dylib")
        if (try? Data(contentsOf: target)) == bytes { return target }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: target)
            try bytes.write(to: target)
            return target
        } catch {
            return nil
        }
    }
}

/// Which app a process belongs to. Browsers play and listen from helper processes
/// (WebKit's GPU process, "Google Chrome Helper"); those count as the browser itself.
enum AppIdentity {
    private typealias ResponsibleFn = @convention(c) (pid_t) -> pid_t
    private static let responsible: ResponsibleFn? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        else { return nil }
        return unsafeBitCast(symbol, to: ResponsibleFn.self)
    }()

    static func app(pid: pid_t, bundleID: String?) -> NSRunningApplication? {
        if pid > 0 {
            if let own = NSRunningApplication(processIdentifier: pid), own.activationPolicy == .regular { return own }
            if let owner = responsible?(pid), owner > 0, owner != pid,
               let app = NSRunningApplication(processIdentifier: owner), app.activationPolicy == .regular {
                return app
            }
        }
        guard var id = bundleID, !id.isEmpty else { return nil }
        // "com.google.Chrome.helper" → "com.google.Chrome".
        while true {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id)
                .first(where: { $0.activationPolicy == .regular }) {
                return app
            }
            guard let dot = id.lastIndex(of: "."), id[..<dot].contains(".") else { return nil }
            id = String(id[..<dot])
        }
    }
}
