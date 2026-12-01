import AppKit
import SwiftUI

/// Now Playing for every app that shows in Control Center (Music, Spotify, browsers, Podcasts,
/// TV, VLC, IINA…), read through NowPlayingHelper. Music and Spotify also get shuffle, repeat,
/// their own volume and favorites through AppleScript (asks for Automation once).
/// If the reader can't run, Halo falls back to Music and Spotify only, as before.
@MainActor
final class MediaController: ObservableObject {
    /// The two players Halo can script for extras.
    enum Player: String {
        case music = "Music"
        case spotify = "Spotify"

        init?(bundleID: String) {
            switch bundleID {
            case "com.apple.Music": self = .music
            case "com.spotify.client": self = .spotify
            default: return nil
            }
        }

        var bundleID: String { self == .music ? "com.apple.Music" : "com.spotify.client" }
        var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }
        var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
    }

    /// The app that is playing.
    struct Source: Equatable {
        let bundleID: String
        let name: String
        let icon: NSImage?
        let pid: pid_t

        static func == (a: Source, b: Source) -> Bool { a.bundleID == b.bundleID && a.pid == b.pid }

        init(bundleID: String, pid: pid_t = 0) {
            self.bundleID = bundleID
            self.pid = pid
            let running = pid > 0 ? NSRunningApplication(processIdentifier: pid) : nil
            let url = running?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            name = running?.localizedName
                ?? url.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
                ?? bundleID
            icon = running?.icon ?? url.map { NSWorkspace.shared.icon(forFile: $0.path) }
        }

        func activate() {
            if pid > 0, let app = NSRunningApplication(processIdentifier: pid), app.activate(options: []) { return }
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    @Published private(set) var source: Source?
    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var isPlaying = false
    @Published private(set) var artwork: NSImage?
    @Published private(set) var accent: Color = .white
    @Published private(set) var duration: Double = 0
    @Published private(set) var shuffle = false
    @Published private(set) var repeatMode: RepeatMode = .off
    /// Shuffle and repeat only show when the playing app supports them.
    @Published private(set) var canShuffle = false
    @Published private(set) var canRepeat = false
    @Published private(set) var volume: Double = 50
    /// True when the slider moves the Mac's volume (apps without their own volume).
    @Published private(set) var volumeIsSystem = false
    /// nil when the player can't favorite from outside.
    @Published private(set) var isFavorite: Bool?
    /// 9 saturated colors from the cover, for the Aurora background.
    @Published private(set) var palette: [Color] = []
    @Published private var position: Double = 0
    private var positionDate = Date()
    private var artworkKey = ""
    private var extrasKey = ""
    private var lastVolumeSend = Date.distantPast
    private var demoMode = false
    private let helper = NowPlayingHelper()
    /// The reader answered: it is the source of truth, not the Music/Spotify notifications.
    private var helperLive = false

    enum RepeatMode {
        case off, all, one
        var musicValue: String {
            switch self {
            case .off: return "off"
            case .all: return "all"
            case .one: return "one"
            }
        }
    }

    /// Music or Spotify, which Halo can script for extras.
    var player: Player? { source.flatMap { Player(bundleID: $0.bundleID) } }

    var hasTrack: Bool { !title.isEmpty }

    /// Two or three colors from the cover for gradients; a vivid default otherwise.
    var accentColors: [Color] {
        palette.count >= 9 ? [palette[0], palette[4], palette[8]]
            : [Color(red: 1, green: 0.3, blue: 0.55), Color(red: 0.55, green: 0.3, blue: 1)]
    }

    var elapsed: Double {
        let e = position + (isPlaying ? Date().timeIntervalSince(positionDate) : 0)
        return duration > 0 ? min(max(e, 0), duration) : max(e, 0)
    }

    init() {
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(musicChanged(_:)),
                        name: Notification.Name("com.apple.Music.playerInfo"), object: nil)
        dnc.addObserver(self, selector: #selector(spotifyChanged(_:)),
                        name: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appTerminated(_:)),
                                                          name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        helper.onMessage = { [weak self] message in self?.receive(message) }
        helper.onUnavailable = { [weak self] in
            guard let self else { return }
            self.helperLive = false
            self.refresh()
        }
        helper.start()
        // No answer from the reader yet: show Music or Spotify meanwhile.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.helperLive else { return }
                self.refresh()
            }
        }
    }

    // MARK: Reader (all apps)

    private func receive(_ m: [String: Any]) {
        guard !demoMode else { return }
        if m["ready"] != nil {
            helperLive = true
            return
        }
        helperLive = true
        if m["empty"] != nil {
            clear()
            return
        }
        let pid = (m["pid"] as? NSNumber)?.int32Value ?? 0
        let reported = (m["parent"] as? String) ?? (m["bundle"] as? String)
        let app = AppIdentity.app(pid: pid, bundleID: reported)
        let bundleID = app?.bundleIdentifier ?? reported ?? ""
        let newSource = Source(bundleID: bundleID, pid: app?.processIdentifier ?? 0)
        if newSource != source { source = newSource }

        let newTitle = (m["title"] as? String) ?? ""
        var newArtist = (m["artist"] as? String) ?? ""
        if newArtist.isEmpty { newArtist = (m["album"] as? String) ?? "" }
        if newArtist.isEmpty { newArtist = newSource.name }
        let trackChanged = newTitle != title || newArtist != artist
        title = newTitle
        artist = newArtist

        let rate = (m["playbackrate"] as? NSNumber)?.doubleValue ?? 0
        isPlaying = ((m["playing"] as? Bool) ?? false) || rate > 0
        duration = (m["duration"] as? NSNumber)?.doubleValue ?? 0
        if let e = (m["elapsedtime"] as? NSNumber)?.doubleValue {
            let stamp = (m["timestamp"] as? NSNumber)?.doubleValue ?? Date().timeIntervalSince1970
            position = e
            positionDate = Date(timeIntervalSince1970: stamp)
            // Some players report a paused position with an old timestamp; that's fine. A playing
            // one moves at its own rate (podcasts at 1.5×).
            if isPlaying, rate > 0, rate != 1 {
                position = e + Date().timeIntervalSince(positionDate) * (rate - 1)
            }
        } else if trackChanged {
            position = 0
            positionDate = Date()
        }

        // Artwork: the image comes once per cover; later lines only carry its id.
        if let id = m["artworkID"] as? String {
            if let base64 = m["artwork"] as? String, let data = Data(base64Encoded: base64) {
                artworkKey = id
                setArtwork(NSImage(data: data))
            } else if id != artworkKey {
                helper.send("refresh")
            }
        } else if player == .spotify {
            loadArtwork(for: .spotify)
        } else if trackChanged || !artworkKey.isEmpty {
            artworkKey = ""
            setArtwork(nil)
        }

        if let p = player {
            // Music and Spotify: their own shuffle, repeat, volume and favorite.
            canShuffle = true
            canRepeat = true
            volumeIsSystem = false
            let key = "\(p.rawValue)|\(title)|\(artist)|\(isPlaying)"
            if key != extrasKey {
                extrasKey = key
                loadExtras(for: p)
            }
        } else {
            let shuffleMode = (m["shufflemode"] as? NSNumber)?.intValue ?? 0
            let repeatValue = (m["repeatmode"] as? NSNumber)?.intValue ?? 0
            canShuffle = shuffleMode > 0
            canRepeat = repeatValue > 0
            shuffle = shuffleMode > 1
            repeatMode = repeatValue == 2 ? .one : (repeatValue == 3 ? .all : .off)
            isFavorite = nil
            if !volumeIsSystem || trackChanged {
                volumeIsSystem = true
                volume = Self.systemVolume() ?? volume
            }
        }
    }

    // MARK: Music and Spotify (extras, and everything when the reader can't run)

    @objc private func musicChanged(_ n: Notification) { apply(n.userInfo, from: .music) }
    @objc private func spotifyChanged(_ n: Notification) { apply(n.userInfo, from: .spotify) }

    @objc private func appTerminated(_ n: Notification) {
        guard let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == source?.bundleID else { return }
        clear()
    }

    private func apply(_ info: [AnyHashable: Any]?, from p: Player) {
        guard !demoMode, let info else { return }
        // The reader already reports these; only shuffle, repeat and favorite can change here.
        if helperLive {
            if p == player { loadExtras(for: p) }
            return
        }
        let state = (info["Player State"] as? String) ?? ""
        if state == "Stopped" {
            if player == p { clear() }
            return
        }
        // Don't let a paused player steal the notch from one that is playing.
        if p != player, isPlaying, state != "Playing" { return }

        source = Source(bundleID: p.bundleID)
        if let name = info["Name"] as? String { title = name }
        artist = (info["Artist"] as? String) ?? ""
        isPlaying = state == "Playing"
        if let total = (info["Total Time"] as? NSNumber) ?? (info["Duration"] as? NSNumber) {
            duration = total.doubleValue / 1000
        }
        if let pos = info["Playback Position"] as? NSNumber {
            position = pos.doubleValue
            positionDate = Date()
        }
        refresh()
    }

    /// Reads exact state, position and artwork from Music or Spotify (fallback only).
    func refresh() {
        guard !demoMode, !helperLive else { return }
        let running: [Player] = [.spotify, .music].filter(\.isRunning)
        var best: (Player, NSAppleEventDescriptor)?
        for p in running {
            let script = "tell application \"\(p.rawValue)\" to get {player state as string, name of current track, artist of current track, duration of current track, player position}"
            guard let d = run(script) else { continue }
            let playing = d.atIndex(1)?.stringValue == "playing"
            if best == nil || playing { best = (p, d) }
            if playing { break }
        }
        guard let best else {
            if running.isEmpty { clear() }
            return
        }
        let (p, d) = best
        source = Source(bundleID: p.bundleID)
        title = d.atIndex(2)?.stringValue ?? title
        artist = d.atIndex(3)?.stringValue ?? artist
        let dur = d.atIndex(4)?.doubleValue ?? 0
        duration = p == .spotify ? dur / 1000 : dur
        position = d.atIndex(5)?.doubleValue ?? 0
        positionDate = Date()
        isPlaying = d.atIndex(1)?.stringValue == "playing"
        canShuffle = true
        canRepeat = true
        volumeIsSystem = false
        loadArtwork(for: p)
        loadExtras(for: p)
    }

    private func loadExtras(for p: Player) {
        switch p {
        case .music:
            if let d = run("tell application \"Music\" to get {shuffle enabled, song repeat as string, sound volume}") {
                shuffle = d.atIndex(1)?.booleanValue ?? false
                switch d.atIndex(2)?.stringValue {
                case "all": repeatMode = .all
                case "one": repeatMode = .one
                default: repeatMode = .off
                }
                volume = Double(d.atIndex(3)?.int32Value ?? 50)
            }
            isFavorite = run("tell application \"Music\" to get favorited of current track")?.booleanValue
                ?? run("tell application \"Music\" to get loved of current track")?.booleanValue
        case .spotify:
            if let d = run("tell application \"Spotify\" to get {shuffling, repeating, sound volume}") {
                shuffle = d.atIndex(1)?.booleanValue ?? false
                repeatMode = (d.atIndex(2)?.booleanValue ?? false) ? .all : .off
                volume = Double(d.atIndex(3)?.int32Value ?? 50)
            }
            isFavorite = nil
        }
    }

    // MARK: Seek, shuffle, repeat, volume, favorite

    func seek(to seconds: Double) {
        guard source != nil else { return }
        let target = min(max(0, seconds), max(duration - 1, 0))
        position = target
        positionDate = Date()
        if helperLive {
            helper.send("seek \(target)")
        } else if let p = player {
            run("tell application \"\(p.rawValue)\" to set player position to \(target)")
        }
    }

    func skip(by delta: Double) { seek(to: elapsed + delta) }

    func toggleShuffle() {
        shuffle.toggle()
        if let p = player {
            run(p == .music
                ? "tell application \"Music\" to set shuffle enabled to \(shuffle)"
                : "tell application \"Spotify\" to set shuffling to \(shuffle)")
        } else {
            helper.send("shuffle \(shuffle ? 3 : 1)")
        }
    }

    func cycleRepeat() {
        switch player {
        case .music:
            repeatMode = repeatMode == .off ? .all : (repeatMode == .all ? .one : .off)
            run("tell application \"Music\" to set song repeat to \(repeatMode.musicValue)")
        case .spotify:
            repeatMode = repeatMode == .off ? .all : .off
            run("tell application \"Spotify\" to set repeating to \(repeatMode != .off)")
        case nil:
            repeatMode = repeatMode == .off ? .all : (repeatMode == .all ? .one : .off)
            helper.send("repeat \(repeatMode == .off ? 1 : (repeatMode == .one ? 2 : 3))")
        }
    }

    func setVolume(_ value: Double, commit: Bool) {
        volume = value
        guard commit || Date().timeIntervalSince(lastVolumeSend) > 0.08 else { return }
        lastVolumeSend = Date()
        if let p = player, !volumeIsSystem {
            run("tell application \"\(p.rawValue)\" to set sound volume to \(Int(value.rounded()))")
        } else {
            run("set volume output volume \(Int(value.rounded()))")
        }
    }

    func toggleFavorite() {
        guard player == .music, let fav = isFavorite else { return }
        isFavorite = !fav
        if run("tell application \"Music\" to set favorited of current track to \(!fav)") == nil {
            run("tell application \"Music\" to set loved of current track to \(!fav)")
        }
    }

    private static func systemVolume() -> Double? {
        var error: NSDictionary?
        let value = NSAppleScript(source: "output volume of (get volume settings)")?.executeAndReturnError(&error)
        return error == nil ? value.map { Double($0.int32Value) } : nil
    }

    /// Sample track for screenshots (nothing from the real player is shown).
    func loadDemo() {
        demoMode = true
        source = Source(bundleID: Player.music.bundleID)
        canShuffle = true
        canRepeat = true
        title = "Golden Hour Drive"
        artist = "The Night Signals"
        duration = 224
        position = 81
        positionDate = Date()
        isPlaying = true
        shuffle = true
        repeatMode = .all
        volume = 72
        isFavorite = true
        let art = NSImage(size: NSSize(width: 600, height: 600), flipped: false) { rect in
            let colors = [NSColor(srgbRed: 1, green: 0.42, blue: 0.3, alpha: 1), NSColor(srgbRed: 0.85, green: 0.2, blue: 0.6, alpha: 1),
                          NSColor(srgbRed: 0.3, green: 0.15, blue: 0.7, alpha: 1)]
            NSGradient(colors: colors)?.draw(in: rect, angle: -60)
            NSColor(srgbRed: 1, green: 0.85, blue: 0.4, alpha: 0.95).setFill()
            NSBezierPath(ovalIn: NSRect(x: 190, y: 250, width: 220, height: 220)).fill()
            NSColor(srgbRed: 0.12, green: 0.05, blue: 0.25, alpha: 0.9).setFill()
            let hills = NSBezierPath()
            hills.move(to: NSPoint(x: 0, y: 0))
            hills.line(to: NSPoint(x: 0, y: 220))
            hills.curve(to: NSPoint(x: 600, y: 200), controlPoint1: NSPoint(x: 200, y: 330), controlPoint2: NSPoint(x: 380, y: 90))
            hills.line(to: NSPoint(x: 600, y: 0))
            hills.close()
            hills.fill()
            return true
        }
        setArtwork(art)
    }

    // MARK: Controls

    func playPause() {
        position = elapsed
        positionDate = Date()
        if helperLive {
            isPlaying.toggle()
            helper.send(source == nil ? "play" : "toggle")
            return
        }
        guard let p = player ?? [.spotify, .music].first(where: \.isRunning) else {
            run("tell application \"Music\" to play")
            return
        }
        isPlaying.toggle()
        run("tell application \"\(p.rawValue)\" to playpause")
        refreshSoon()
    }

    func next() { send("next", script: "next track") }
    func previous() { send("previous", script: "previous track") }

    private func send(_ command: String, script: String) {
        if helperLive {
            helper.send(command)
            return
        }
        guard let p = player else { return }
        run("tell application \"\(p.rawValue)\" to \(script)")
        refreshSoon()
    }

    private func refreshSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    // MARK: Artwork

    private func loadArtwork(for p: Player) {
        let key = "\(p.rawValue)|\(title)|\(artist)"
        guard key != artworkKey else { return }
        artworkKey = key
        switch p {
        case .music:
            let data = run("tell application \"Music\" to get raw data of artwork 1 of current track")?.data
            setArtwork(data.flatMap { NSImage(data: $0) })
        case .spotify:
            guard let s = run("tell application \"Spotify\" to get artwork url of current track")?.stringValue,
                  let url = URL(string: s) else {
                setArtwork(nil)
                return
            }
            URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, self.artworkKey == key else { return }
                        self.setArtwork(data.flatMap { NSImage(data: $0) })
                    }
                }
            }.resume()
        }
    }

    private func setArtwork(_ image: NSImage?) {
        artwork = image
        accent = image?.averageColor.map { Color(nsColor: $0.vivid) } ?? .white
        palette = image?.colorGrid(3).map { Color(nsColor: $0.saturated) } ?? []
    }

    private func clear() {
        source = nil
        extrasKey = ""
        canShuffle = false
        canRepeat = false
        isFavorite = nil
        title = ""
        artist = ""
        isPlaying = false
        duration = 0
        position = 0
        artworkKey = ""
        setArtwork(nil)
    }

    @discardableResult
    private func run(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? result : nil
    }
}

extension NSImage {
    /// Average color, used to tint the glow and the audio bars.
    var averageColor: NSColor? {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        let ok = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard ok else { return nil }
        return NSColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
    }
}

extension NSImage {
    /// The image shrunk to n×n pixels: a cheap palette.
    func colorGrid(_ n: Int) -> [NSColor] {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        var px = [UInt8](repeating: 0, count: n * n * 4)
        let ok = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard ok else { return [] }
        return (0..<(n * n)).map { i in
            NSColor(red: CGFloat(px[i * 4]) / 255, green: CGFloat(px[i * 4 + 1]) / 255,
                    blue: CGFloat(px[i * 4 + 2]) / 255, alpha: 1)
        }
    }
}

extension NSColor {
    /// Pushed toward full saturation for the Aurora background; greys stay grey.
    var saturated: NSColor {
        guard let c = usingColorSpace(.deviceRGB) else { return self }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let sat = s < 0.08 ? s : min(1, max(s * 1.5, 0.65))
        return NSColor(hue: h, saturation: sat, brightness: max(b, 0.7), alpha: 1)
    }

    /// Same hue, but bright enough to read on a dark notch.
    var vivid: NSColor {
        guard let c = usingColorSpace(.deviceRGB) else { return self }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return NSColor(hue: h, saturation: min(1, s * 1.25), brightness: max(b, 0.8), alpha: 1)
    }
}
