import AVFoundation
import SwiftUI

/// `FreeGlyph --self-test [folder]` checks the logic and, given a folder, renders each view there as a PNG.
func selfTest(output: String?) {
    precondition(parseLRC("[ar: x]\n[00:12.50] b\n[00:01.00][01:02.5]a\r\nplain")
        == [LyricLine(time: 1, text: "a"), LyricLine(time: 12.5, text: "b"), LyricLine(time: 62.5, text: "a")])
    precondition(clock(65) == "1:05" && clock(3661) == "1:01:01" && clock(-1) == "0:00" && clock(.infinity) == "0:00")
    precondition(weatherSymbol(0, day: true) == "sun.max.fill" && weatherSymbol(0, day: false) == "moon.stars.fill" && weatherSymbol(75, day: true) == "cloud.snow.fill")

    precondition(meetingLink(in: "Join https://us02web.zoom.us/j/123 now")?.host() == "us02web.zoom.us")
    precondition(meetingLink(in: "https://evilzoom.us/j/1 http://zoom.us/j/1 https://zoom.us.evil.com/") == nil)
    precondition(Updates.isNewer("v1.10", than: "1.9") && !Updates.isNewer("1.1", than: "1.1"))
    let key = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: 1 << 16 | 0xA << 8, data2: -1)!
    precondition(MediaKeys.decode(key)! == (1, true))
    precondition(Levels.deliberate(from: 0.5, to: 0.5625) && Levels.deliberate(from: 0.5, to: 0.4375) && !Levels.deliberate(from: 0.5, to: 0.51))
    func press(_ flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: "g", charactersIgnoringModifiers: "g", isARepeat: false, keyCode: 5)!
    }
    precondition(Shortcuts.combo(press([.shift])) == nil && Shortcuts.combo(press([.control, .option]))?.label == "⌃⌥G")
    let tally = testAgentTally()
    precondition(parseLayouts("Music+Timer,Bogus,Shelf+Weather,Timer+Timer") == [[.music, .timer], [.weather], [.timer]] && parseLayouts("").count == 3)
    precondition(sungCharacters(in: "abcdefghij", start: 10, next: 10.5, at: 10.25) == 5 && sungCharacters(in: "abc", start: 10, next: nil, at: 9) == 0 && sungCharacters(in: "abc", start: 10, next: nil, at: 99) == 3)
    precondition(parseNettop(",bytes_in,bytes_out,\nSome.app.12,100,20,\nbad,1,2,") == [12: 120])
    precondition(["/etc/hosts", "https://a.b/c", "text:hi"].allSatisfy { ShelfEntry(stored: $0)?.stored == $0 } && ShelfEntry(stored: "javascript:x") == nil)
    precondition(orderedTabs("Timer,Bogus,Music,Timer").prefix(3) == [.timer, .music, .agenda] && orderedTabs("").count == Tab.allCases.count)
    precondition(timerPresets("5, 10,x 5 0 9999 25") == [5, 10, 25])
    testCountdown()
    testClipboard()
    testFocus()
    testPlayers()
    testAgentHooks()
    testServersAndSnippets()
    testWatchers()
    testCalls()
    testVoice()
    precondition(batteryWarning(from: 0.21, to: 0.2) && !batteryWarning(from: 0.2, to: 0.19) && batteryWarning(from: 0.11, to: 0.09) && batteryWarning(from: nil, to: 0.15) && !batteryWarning(from: nil, to: 0.5))
    precondition(headphoneKind("Sam's AirPods Pro") == ("airpodspro", "AirPods Pro") && headphoneKind("WH-1000XM5") == ("headphones", "WH-1000XM5"))
    let report = Data(#"{"SPBluetoothDataType":[{"device_connected":[{"Sam's AirPods Pro":{"device_address":"AA:BB:CC:00:11:22","device_batteryLevelLeft":"85%","device_batteryLevelRight":"80%","device_batteryLevelCase":"10%"}}]}]}"#.utf8)
    precondition(headphoneLevel(report, address: "aa-bb-cc-00-11-22") == 0.8 && headphoneLevel(report, address: "00-00") == nil)
    precondition(Paste.key < 128)
    precondition(NSColor(hex: "#FF9F0A")?.hex == "#FF9F0A" && NSColor(hex: "red") == nil)

    let state = AppState()
    state.agents.report = AgentReport(tally)
    state.media.apply(["title": "Test Song", "artist": "Test Artist", "durationMicros": 200_000_000, "elapsedTimeMicros": 50_000_000,
                       "timestampEpochMicros": (Date().timeIntervalSince1970 - 10) * 1_000_000, "playing": true])
    precondition(abs(state.media.position - 60) < 1)
    let cover = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1200, pixelsHigh: 1200, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: cover)
    NSGradient(starting: .systemOrange, ending: .systemPink)!.draw(in: NSRect(x: 0, y: 0, width: 1200, height: 1200), angle: 60)
    NSGraphicsContext.current = nil
    state.media.setArtwork(cover.representation(using: .png, properties: [:])!.base64EncodedString())
    precondition(state.media.art?.size.width == 400 && state.media.tint!.redComponent > 0.8)

    if let output {
        let folder = URL(fileURLWithPath: output)
        func render(_ name: String, _ size: CGSize, _ content: some View) {
            let view = NSHostingView(rootView: content)
            view.frame = CGRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = view
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try! bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name + ".png"))
        }
        render("closed", state.closedSize, RootView(state: state))
        state.hud = Hud(symbol: "speaker.wave.2.fill", level: 0.6)
        render("hud", state.closedSize, RootView(state: state))
        state.hud = nil
        state.open = true
        for tab in Tab.allCases { state.show(tab); render(tab.rawValue, state.openSize, RootView(state: state)) }
        state.show(.voice)
        render("Assistant", state.openSize, RootView(state: state))
        for page in Prefs.shared.layouts.indices { state.showPage(page); render("Layout \(page + 1)", state.openSize, RootView(state: state)) }
        for pane in Prefs.Pane.allCases { Prefs.shared.pane = pane; render("Settings \(pane.rawValue)", CGSize(width: 660, height: 560), SettingsView(state: state)) }
    }
    print("self-test passed")
}

private func testAgentTally() -> AgentTally {
    var tally = AgentTally(since: Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_767_268_800))) // 1 January 2026, noon UTC
    func claude(_ id: String, _ time: String, _ output: Int) -> String {
        #"{"timestamp":"\#(time)","cwd":"/x/demo","message":{"id":"\#(id)","usage":{"input_tokens":10,"cache_creation_input_tokens":5,"cache_read_input_tokens":100,"output_tokens":\#(output)}}}"#
    }
    func codex(_ total: Int) -> String {
        #"{"timestamp":"2026-01-01T12:00:00.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":\#(total)},"last_token_usage":{"input_tokens":50,"cached_input_tokens":20,"output_tokens":7},"model_context_window":1000},"rate_limits":{"primary":{"used_percent":42.0,"window_minutes":300,"resets_at":4000000000}}}}"#
    }
    // The same reply twice counts once, and yesterday's not at all. The same goes for a repeated Codex total.
    for line in [claude("a", "2026-01-01T12:00:00.000Z", 1), claude("a", "2026-01-01T12:00:01.000Z", 3), claude("b", "2025-12-30T12:00:00.000Z", 9)] {
        tally.read(Data(line.utf8), file: "/c.jsonl", isClaude: true)
    }
    for line in [codex(57), codex(57), codex(114), "not json \"token_count\""] { tally.read(Data(line.utf8), file: "/x.jsonl", isClaude: false) }
    precondition(tally.claude == [tally.since: Usage(fresh: 18, cached: 100)] && tally.codex == [tally.since: Usage(fresh: 74, cached: 40)])
    precondition(tally.codexLimit?.percent == 42 && tally.sessions["/c.jsonl"]?.project == "demo")

    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    try! Data("one\ntwo\npart".utf8).write(to: file)
    var lines: [String] = []
    let next = try! readLines(file, from: 0) { lines.append(String(decoding: $0, as: UTF8.self)) }
    precondition(lines == ["one", "two"] && next == 8)
    return tally
}

private func testCountdown() {
    let c = Countdown()
    c.turn(50) // 15 min + 50 wraps to 5 min without touching the hours
    precondition(c.length == 300)
    c.unit = .second
    c.turn(-1)
    precondition(c.length == 359)
    c.start(seconds: 100)
    c.pause()
    precondition(c.end == nil && abs(c.left - 100) < 1 && c.timerActive)
    c.add(seconds: 60)
    c.resume()
    precondition(c.end != nil && abs(c.left - 160) < 1)
    c.stop()
    c.toggleWatch()
    precondition(c.active && !c.timerActive)
}

/// Uses a private pasteboard, never the real clipboard.
private func testClipboard() {
    let pins = FileManager.default.temporaryDirectory.appending(path: "FreeGlyph-test-pins-\(getpid())")
    let board = NSPasteboard(name: .init("FreeGlyph-test-\(getpid())")), history = Clipboard(board, pins: pins)
    defer { history.clear(); board.releaseGlobally(); try? FileManager.default.removeItem(at: pins) }
    func put(_ text: String, marker: String? = nil) {
        board.clearContents()
        board.setString(text, forType: .string)
        if let marker { board.setString("", forType: .init(marker)) }
        history.check()
    }
    put("secret", marker: "org.nspasteboard.ConcealedType")
    precondition(history.clips.isEmpty)
    for i in 0..<55 { put("item \(i)") }
    precondition(history.clips.count == 50 && history.clips[0].preview == "item 54" && history.clips[49].preview == "item 5")
    put("item 20") // copying the same thing again moves it up instead of adding it twice
    precondition(history.clips.count == 50 && history.clips[0].preview == "item 20")
    precondition(history.copy(history.clips[3]) && board.string(forType: .string) == history.clips[0].preview)
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 600, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.representation(using: .png, properties: [:])!
    board.clearContents()
    board.setData(image, forType: .png)
    history.check()
    precondition(history.clips[0].kind == .image && history.clips[0].thumbnail?.size.width == 200)
    put("https://example.com/a")
    precondition(history.clips[0].kind == .link && history.copy(history.clips[1]) && board.data(forType: .png) == image)

    // Pinned clips survive clearing, newer copies and a restart, and can still be found and pasted.
    put("the parcel code is 4471")
    history.togglePin(history.clips[0])
    for i in 0..<60 { put("later \(i)") }
    precondition(history.clips.count == 51 && history.matching("")[0].pinned && history.matching("CODE parcel").map(\.preview) == ["the parcel code is 4471"] && history.matching("nothing").isEmpty)
    history.clear()
    precondition(history.clips.count == 1)
    let restarted = Clipboard(board, pins: pins)
    restarted.enabled = true
    precondition(restarted.clips.count == 1 && restarted.clips[0].digest == history.clips[0].digest && restarted.copy(restarted.clips[0]) && board.string(forType: .string) == "the parcel code is 4471")
    restarted.enabled = false
    restarted.togglePin(restarted.clips[0])
    precondition(!restarted.clips[0].pinned && restarted.contents(restarted.clips[0]).count == 1 && (try! FileManager.default.contentsOfDirectory(atPath: pins.path)).isEmpty)
    restarted.clear()
}

private func testFocus() {
    let f = Focus()
    f.start()
    precondition(f.phase == .work && f.clock.timerActive)
    f.skip() // to the break, which starts by itself
    precondition(f.phase == .rest && f.done == 1 && f.clock.timerActive && f.minutes == Prefs.shared.breakMinutes)
    f.skip() // work waits to be started
    precondition(f.phase == .work && !f.clock.timerActive && f.done == 1)
    for _ in 0..<3 { f.start(); f.skip(); if f.done < 4 { f.skip() } }
    precondition(f.done == 4 && f.minutes == Prefs.shared.breakMinutes * 3)
    f.skip()
    precondition(f.done == 0 && f.phase == .work)
}

private func testPlayers() {
    func p(_ app: String, _ playing: Bool, active: Bool = false) -> [String: Any] { ["app": app, "title": app, "artist": NSNull(), "playing": playing, "active": active] }
    let media = Media()
    media.show(Player.list(["players": [p("b", false), p("a", true, active: true), p("a", false)]]))
    precondition(media.players.map(\.app) == ["a", "b"] && !media.listing && media.players[0].controllable && !media.players[1].controllable)
    media.show(Player.list(["players": [p("b", true, active: true), p("a", true)]])) // a second one starts
    precondition(media.listing)
    media.listing = false
    media.show(Player.list(["players": [p("b", true), p("a", true, active: true)]])) // closing the list isn't undone by the next update
    precondition(!media.listing)
    media.listing = true
    media.show(Player.list(["players": [p("b", true)]]))
    precondition(!media.listing)
}

/// `precondition` for values that can throw.
private func expect(_ ok: Bool, line: UInt = #line) { precondition(ok, line: line) }

private func temporaryFolder(_ work: (URL) throws -> Void) {
    let folder = FileManager.default.temporaryDirectory.appending(path: "FreeGlyph test \(UUID().uuidString)").resolvingSymlinksInPath()
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try! work(folder)
}

private func testAgentHooks() {
    temporaryFolder { home in
        let file = AgentHooks.file(.claude, home: home), files = FileManager.default
        func json() throws -> NSDictionary { try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! NSDictionary }
        do { try AgentHooks.set(.claude, on: true, home: home); preconditionFailure() } catch {} // not installed
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let mine = #"{"model":"x","hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}],"PreToolUse":[{"matcher":"Bash","hooks":[]}]}}"#
        try Data(mine.utf8).write(to: file)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        let before = try json()
        try AgentHooks.set(.claude, on: true, home: home)
        try AgentHooks.set(.claude, on: true, home: home) // twice adds nothing more
        let stops = (try json()["hooks"] as! NSDictionary)["Stop"] as! NSArray
        try expect(AgentHooks.connected(.claude, home: home) && stops.count == 2 && json()["model"] as? String == "x")
        try expect(String(contentsOf: file.appendingPathExtension("before-freeglyph"), encoding: .utf8) == mine)
        try expect(files.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        try AgentHooks.set(.claude, on: false, home: home)
        try expect(json() == before && !AgentHooks.connected(.claude, home: home))
        try Data("{ // a comment".utf8).write(to: file)
        do { try AgentHooks.set(.claude, on: true, home: home); preconditionFailure() } catch {}
        try expect(String(contentsOf: file, encoding: .utf8) == "{ // a comment")

        // The command itself: silent without the app, one file with it.
        let folder = home.appending(path: "Library/Application Support/FreeGlyph/Agents")
        func run() throws -> Int32 {
            let process = Process(), input = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", AgentHooks.command(.codex)]
            process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin", "__CFBundleIdentifier": "com.apple.Terminal"]
            process.standardInput = input
            try process.run()
            try input.fileHandleForWriting.write(contentsOf: Data(#"{"session_id":"s1","hook_event_name":"PermissionRequest","cwd":"/x/demo"}"#.utf8))
            try input.fileHandleForWriting.close()
            process.waitUntilExit()
            return process.terminationStatus
        }
        try expect(run() == 0 && !files.fileExists(atPath: folder.path))
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try expect(run() == 0)
        let left = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let alert = AgentAlert(try Data(contentsOf: left[0]), name: left[0].lastPathComponent)!
        precondition(left.count == 1 && alert.title == "Codex needs you" && alert.project == "demo" && alert.app == "com.apple.Terminal")
    }
    precondition(AgentAlert(Data(#"{"session_id":"s","hook_event_name":"PreToolUse"}"#.utf8), name: "claude.a.none.json") == nil)
    let alerts = AgentAlerts(folder: URL(fileURLWithPath: "/nowhere")), now = Date()
    var shown = 0
    alerts.onAlert = { _ in shown += 1 }
    func event(_ name: String, _ after: Double) -> AgentAlert { AgentAlert(Data(#"{"session_id":"s","hook_event_name":"\#(name)"}"#.utf8), name: "claude.a.none.json", date: now + after)! }
    alerts.receive(event("PermissionRequest", 0)); alerts.receive(event("Notification", 6)); alerts.receive(event("Stop", 60))
    precondition(shown == 2 && alerts.alerts.count == 1 && alerts.alerts[0].title == "Claude finished" && alerts.alerts[0].app == nil)
}

private func testServersAndSnippets() {
    let found = parseListeners("p12\nf3\nn127.0.0.1:3000\nf4\nn[::1]:3000\np13\nn*:5432\nnbad\n")
    precondition(found.map(\.port) == [3000, 5432] && found.map(\.pid) == [12, 13] && found.map(\.shared) == [false, true])
    precondition(Servers.isDeveloperTool("/opt/homebrew/bin/node") && !Servers.isDeveloperTool("/usr/libexec/rapportd") && !Servers.isDeveloperTool("/Applications/Spotify.app/Contents/MacOS/Spotify"))
    temporaryFolder { folder in
        let file = folder.appending(path: "Snippets.json"), snippets = Snippets(file: file)
        snippets.list = [Snippet(name: "Logs", text: "docker logs -f api"), Snippet(text: "git push")]
        precondition(Snippets(file: file).list == snippets.list && snippets.matching("log API").count == 1 && snippets.matching("").count == 2)
        try Data("broken".utf8).write(to: file)
        Snippets(file: file).list = [Snippet(text: "x")]
        try expect(String(contentsOf: file, encoding: .utf8) == "broken") // still there to repair
    }
}

private func testWatchers() {
    func wait(_ until: () -> Bool) { for _ in 0..<40 where !until() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) } }
    temporaryFolder { folder in
        // Of four new files, only the finished download counts, and an old one doesn't.
        let old = folder.appending(path: "old.zip")
        for name in ["old.zip", "a (1).zip", "b.zip.crdownload", "mine.txt"] { try Data("x".utf8).write(to: folder.appending(path: name)) }
        for name in ["old.zip", "a (1).zip", "b.zip.crdownload"] { setxattr(folder.appending(path: name).path, "com.apple.quarantine", "0081", 4, 0, 0) }
        try FileManager.default.setAttributes([.modificationDate: Date() - 900, .creationDate: Date() - 900], ofItemAtPath: old.path)
        precondition(Downloads.arrived(in: folder, since: Date() - 60).map(\.url.lastPathComponent) == ["a (1).zip"])

        let screenshots = Screenshots(folder: folder)
        var found: [String] = []
        screenshots.onNew = { found.append($0.lastPathComponent) }
        screenshots.enabled = true
        let shot = folder.appending(path: "shot.png"), page = NSImage(size: NSSize(width: 700, height: 120), flipped: false) { box in
            NSColor.white.setFill(); box.fill()
            NSAttributedString(string: "Invoice 4471 is due", attributes: [.font: NSFont.systemFont(ofSize: 50), .foregroundColor: NSColor.black]).draw(at: NSPoint(x: 30, y: 30))
            return true
        }
        let picture = NSBitmapImageRep(data: page.tiffRepresentation!)!.representation(using: .png, properties: [:])!
        try picture.write(to: folder.appending(path: "other.png"))
        try picture.write(to: shot)
        setxattr(shot.path, "com.apple.metadata:kMDItemIsScreenCapture", "1", 1, 0, 0)
        try Data().write(to: folder.appending(path: "later.txt"))
        wait { !found.isEmpty }
        precondition(found == ["shot.png"])
        precondition(ScreenText.recognize(picture, .fast) == "Invoice 4471 is due") // the accurate one can take a minute the first time

        precondition(FaceImage.read(shot)?.animation == nil && FaceImage.read(old) == nil)
        let gif = folder.appending(path: "face.gif"), writer = CGImageDestinationCreateWithURL(gif as CFURL, "com.compuserve.gif" as CFString, 3, nil)!
        for _ in 0..<3 { CGImageDestinationAddImage(writer, NSBitmapImageRep(data: picture)!.cgImage!, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.2]] as CFDictionary) }
        precondition(CGImageDestinationFinalize(writer))
        precondition(FaceImage.read(gif)?.frames.count == 3 && abs(FaceImage.read(gif)!.animation!.duration - 0.6) < 0.01)
    }
}

private func testVoice() {
    precondition(question(in: "Hey, Juno, what's 2+2?", after: "juno") == "what's 2+2?" && question(in: "So Juno.", after: "Juno") == "")
    precondition(question(in: "hey free glyph, hi", after: "FreeGlyph") == "hi" && question(in: "You know what? June. Juno's", after: "Juno") == nil && question(in: "anything", after: " ") == nil)
    precondition(Expression.of(.resting).moved(toward: .of(.happy), by: 1) == .of(.happy) && Mood(rawValue: "happy") == .happy)
    precondition(calculate("17 × 6") == "102" && calculate("(1,000 - 1) / 2") == "499.5" && calculate("2^10") == "1024")
    precondition([calculate("alert(1)"), calculate("1/0"), calculate("")].allSatisfy { $0.hasPrefix("That isn't") })

    // A second from a 48 kHz stereo microphone, in the pieces it arrives in.
    let mic = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!, wanted = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
    var frames = 0, level: Float = 0
    let microphone = Microphone(wanted) { frames += Int($0.frameLength); level = loudness($0) }
    for piece in 0..<100 {
        let sound = AVAudioPCMBuffer(pcmFormat: mic, frameCapacity: 480)!
        sound.frameLength = 480
        for i in 0..<480 { for side in 0..<2 { sound.floatChannelData![side][i] = 0.5 * sin(Float(piece * 480 + i) * 2 * .pi * 440 / 48000) } }
        var sample: CMSampleBuffer?, timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48000), presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        CMSampleBufferCreate(allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil, formatDescription: mic.formatDescription, sampleCount: 480, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &sample)
        precondition(CMSampleBufferSetDataBufferFromAudioBufferList(sample!, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, bufferList: sound.audioBufferList) == noErr)
        microphone.hear(sample!)
    }
    precondition(abs(frames - 16000) < 200 && abs(level - 0.354) < 0.03, "\(frames) \(level)")
}

private func testCalls() {
    precondition(callApp("com.google.Chrome.helper", among: ["com.google.Chrome", "com.google.Chrome.canary"]) == "com.google.Chrome")
    precondition(callApp("com.apple.avconferenced", among: ["com.apple.FaceTime"]) == "com.apple.FaceTime" && callApp("com.apple.CoreSpeech", among: ["com.apple.finder"]) == nil)
    let calls = Calls(), start = Date(), zoom = (id: "us.zoom.xos", name: "Zoom")
    calls.update(zoom, now: start)
    precondition(calls.call == nil) // could still be dictation
    calls.update(zoom, now: start + 3)
    precondition(calls.call?.started == start)
    calls.update(nil, now: start + 10)
    precondition(calls.call != nil)
    calls.update(nil, now: start + 20)
    precondition(calls.call == nil)
    calls.update(zoom, now: start + 60); calls.update(zoom, now: start + 64)
    precondition(calls.call?.started == start) // the same call, after muting inside the app
    calls.update(nil, now: start + 90)
    calls.update(zoom, now: start + 900); calls.update(zoom, now: start + 904)
    precondition(calls.call?.started == start + 900)
}
