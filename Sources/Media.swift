import AppKit

/// An app that has something to play.
struct Player: Identifiable, Equatable {
    let app: String, title: String, artist: String, playing: Bool
    let active: Bool // the one macOS sends media commands to
    var id: String { app }
    /// macOS lets other apps control only the active player. These two can also be asked directly.
    var controllable: Bool { active || Media.scriptable.contains(app) }
    var url: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) }
    var name: String { url?.deletingPathExtension().lastPathComponent ?? app }

    static func list(_ payload: [String: Any]) -> [Player] {
        let found = (payload["players"] as? [[String: Any]] ?? []).compactMap { p in
            (p["app"] as? String).map { Player(app: $0, title: p["title"] as? String ?? "", artist: p["artist"] as? String ?? "", playing: p["playing"] as? Bool ?? false, active: p["active"] as? Bool ?? false) }
        }
        return found.sorted { ($0.playing ? 0 : 1, $0.app) < ($1.playing ? 0 : 1, $1.app) }.reduce(into: []) { list, player in if !list.contains(where: { $0.app == player.app }) { list.append(player) } }
    }
}

/// Now playing from any app. macOS only lets Apple-signed processes read it, so the
/// bundled mediaremote-adapter (BSD-3) runs inside /usr/bin/perl and prints JSON lines.
final class Media: ObservableObject {
    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var playing = false
    @Published private(set) var app: String? // bundle identifier of the player
    @Published private(set) var duration = 0.0
    @Published private(set) var art: NSImage?
    @Published private(set) var tint: NSColor? // from the artwork
    @Published private(set) var lyrics: [LyricLine] = []
    @Published var scrub: Double?
    @Published private(set) var players: [Player] = []
    @Published var listing = false // showing the list of players instead of one of them

    private var album = "", elapsed = 0.0, stamp = Date(), rate = 1.0
    private var artHash: Int?
    private var payload: [String: Any] = [:]
    private var lyricsKey = ""
    private var stream: Process?
    private var buffer = Data()

    var position: Double {
        let now = playing ? elapsed + Date().timeIntervalSince(stamp) * rate : elapsed
        return min(max(0, now), duration > 0 ? duration : .infinity)
    }

    private func adapter(_ arguments: [String]) -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [
            Bundle.main.path(forResource: "mediaremote-adapter", ofType: "pl") ?? "",
            Bundle.main.bundlePath + "/Contents/Frameworks/MediaRemoteAdapter.framework",
        ] + arguments
        process.standardError = FileHandle.nullDevice
        process.standardInput = Pipe() // closes when this app ends for any reason, which makes the helper exit
        return process
    }

    func start() {
        let process = adapter(["stream", "--micros", "--players=\(Prefs.shared.player)"])
        let pipe = Pipe()
        process.standardOutput = pipe
        buffer = Data()
        payload = [:]
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            DispatchQueue.main.async { self?.receive(data) }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                if self?.stream === process { self?.start() } // not when it was stopped or replaced on purpose
            }
        }
        stream = process
        do { try process.run() } catch { NSLog("FreeGlyph: now playing unavailable: \(error)") }
    }

    func stop() {
        let process = stream
        stream = nil
        if process?.isRunning == true { process?.terminate() }
    }

    func receive(_ data: Data) {
        buffer.append(data)
        while let end = buffer.firstIndex(of: 10) {
            let line = buffer[..<end]
            let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any]
            if let json, json["type"] as? String == "players", let list = json["payload"] as? [String: Any] {
                show(Player.list(list))
            } else if let json, let update = json["payload"] as? [String: Any] {
                // Updates carry only what changed, so the artwork isn't sent again on every pause or seek.
                if json["diff"] as? Bool != true { payload = [:] }
                for (key, value) in update { payload[key] = value is NSNull ? nil : value }
                if let encoded = update["artworkData"] as? String, encoded.hashValue != artHash { setArtwork(encoded) }
                payload["artworkData"] = payload["artworkData"] == nil ? nil : true // the text form is large and no longer needed
                apply(payload)
            }
            buffer.removeSubrange(...end)
        }
    }

    /// Several apps starting to play at once brings up the list, unless one of them is pinned.
    func show(_ list: [Player]) {
        func sounding(_ players: [Player]) -> Set<String> { Set(players.filter(\.playing).map(\.app)) }
        let now = sounding(list), before = sounding(players)
        if now.count > 1, !now.isSubset(of: before), !now.contains(Prefs.shared.player) { listing = true }
        if list.count < 2 || (now.count < 2 && before.count > 1) { listing = false }
        players = list
    }

    /// Keeps showing one app while it has something to play. An empty name goes back to whatever is playing.
    func pin(_ app: String) {
        listing = false
        guard app != Prefs.shared.player else { return }
        Prefs.shared.player = app
        guard stream != nil else { return }
        stop()
        start()
    }

    func apply(_ p: [String: Any]) {
        func seconds(_ key: String) -> Double? { (p[key] as? NSNumber).map { $0.doubleValue / 1_000_000 } }
        title = p["title"] as? String ?? ""
        artist = p["artist"] as? String ?? ""
        app = p["parentApplicationBundleIdentifier"] as? String ?? p["bundleIdentifier"] as? String
        album = p["album"] as? String ?? ""
        duration = seconds("durationMicros") ?? 0
        elapsed = seconds("elapsedTimeMicros") ?? 0
        stamp = seconds("timestampEpochMicros").map(Date.init(timeIntervalSince1970:)) ?? Date()
        let reported = (p["playbackRate"] as? NSNumber)?.doubleValue ?? 1
        rate = reported > 0 ? reported : 1
        playing = p["playing"] as? Bool ?? false
        if p["artworkData"] == nil, art != nil { (art, tint, artHash) = (nil, nil, nil) }
    }

    func setArtwork(_ encoded: String) {
        artHash = encoded.hashValue
        let image = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters).flatMap { decodeArtwork($0) }
        art = image.map { NSImage(cgImage: $0, size: .zero) }
        tint = image.flatMap(averageColor)?.readableOnBlack
    }

    static let scriptable: Set = ["com.spotify.client", "com.apple.Music"]
    var controllable: Bool { players.first { $0.app == app }?.controllable ?? true }

    private func send(_ command: [String], script: String, to app: String?) {
        guard let app else { return }
        let process: Process
        if let player = players.first(where: { $0.app == app }), !player.active {
            guard Self.scriptable.contains(app) else { return }
            process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", "tell application id \"\(app)\" to \(script)"]
            process.standardOutput = FileHandle.nullDevice
        } else { process = adapter(command + ["--bundle-id=\(app)"]) } // the helper checks that this is still the active app
        do { try process.run() } catch { NSLog("FreeGlyph: media command failed: \(error)") }
    }
    func togglePlay(_ player: Player) { send(["send", "2"], script: "playpause", to: player.app) }
    func togglePlay() { send(["send", "2"], script: "playpause", to: app) }
    func next() { send(["send", "4"], script: "next track", to: app) }
    func previous() { send(["send", "5"], script: "previous track", to: app) }
    func seek(to seconds: Double) {
        elapsed = seconds
        stamp = Date()
        send(["seek", String(Int(seconds * 1_000_000))], script: "set player position to \(Int(seconds))", to: app)
    }

    var trackKey: String { "\(title)\n\(artist)\n\(Int(duration))" }

    /// Sends title, artist, album and duration to lrclib.net. Called only while the music view is showing.
    @MainActor func loadLyrics(enabled: Bool) async {
        struct Reply: Decodable { let syncedLyrics: String? }
        let key = trackKey
        guard enabled, !title.isEmpty, !artist.isEmpty else { lyrics = []; lyricsKey = ""; return }
        guard key != lyricsKey else { return }
        lyricsKey = key
        lyrics = []
        var query = ["track_name": title, "artist_name": artist]
        if !album.isEmpty { query["album_name"] = album }
        if duration > 0 { query["duration"] = String(Int(duration.rounded())) }
        do {
            let reply: Reply = try await getJSON("https://lrclib.net/api/get", query)
            if key == lyricsKey { lyrics = parseLRC(reply.syncedLyrics ?? "") }
        } catch is DecodingError {
        } catch let error as URLError where error.code == .badServerResponse { // no match
        } catch { if key == lyricsKey { lyricsKey = "" } } // offline or cancelled: retry next time
    }
}

/// Decodes at the size the panel needs (Retina, large panel) instead of keeping a full-size cover in memory.
func decodeArtwork(_ data: Data, pixels: Int = 400) -> CGImage? {
    CGImageSourceCreateWithData(data as CFData, nil).flatMap {
        CGImageSourceCreateThumbnailAtIndex($0, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pixels, kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary)
    }
}

/// Averages by drawing into one pixel.
func averageColor(_ image: CGImage) -> NSColor? {
    var pixel = [UInt8](repeating: 0, count: 4)
    guard let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    context.interpolationQuality = .medium
    context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    return withExtendedLifetime(context) { NSColor(srgbRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1) }
}
