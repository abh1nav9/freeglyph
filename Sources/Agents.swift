import Foundation

struct Usage: Equatable {
    var fresh = 0, cached = 0
    mutating func add(_ other: Usage, times: Int = 1) { fresh += other.fresh * times; cached += other.cached * times }
}
enum AgentClient: String, CaseIterable { case codex = "Codex", claude = "Claude Code" }

struct AgentSession: Identifiable {
    let id: String, client: AgentClient
    var project = "", updated = Date.distantPast, context = 0
    var window: Int?
}

/// Daily totals from the JSONL logs Claude Code and Codex keep. Only counts, folder and time are kept.
struct AgentTally {
    struct Limit { let percent: Double, resets: Date, stamp: String }
    let since: Date
    private(set) var claude: [Date: Usage] = [:], codex: [Date: Usage] = [:], codexLimit: Limit?
    var sessions: [String: AgentSession] = [:]
    private var replies: [Int: (day: Date, usage: Usage)] = [:], codexTotals: [String: Int] = [:], lastDay: (stamp: Substring, day: Date)?

    init(since: Date) { self.since = since }

    /// The local day of a UTC log time, to the minute. Neighbouring lines mostly share one, so the last answer is kept.
    private mutating func day(_ stamp: String) -> Date? {
        let minute = stamp.prefix(16)
        if let lastDay, lastDay.stamp == minute { return lastDay.day }
        guard let date = try? Date(minute + ":00Z", strategy: .iso8601) else { return nil }
        lastDay = (minute, Calendar.current.startOfDay(for: date))
        return lastDay?.day
    }

    mutating func read(_ line: Data, file: String, isClaude: Bool) {
        let marks = isClaude ? Self.claudeMarks : Self.codexMarks
        guard marks.contains(where: { line.range(of: $0) != nil }),
              let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let stamp = json["timestamp"] as? String, let day = day(stamp) else { return }
        var session = sessions[file] ?? AgentSession(id: file, client: isClaude ? .claude : .codex)
        defer { sessions[file] = session }
        func count(_ d: [String: Any], _ key: String) -> Int { d[key] as? Int ?? 0 }

        if isClaude {
            if let cwd = json["cwd"] as? String { session.project = (cwd as NSString).lastPathComponent }
            guard let message = json["message"] as? [String: Any], let id = message["id"] as? String,
                  let usage = message["usage"] as? [String: Any] else { return }
            let input = count(usage, "input_tokens") + count(usage, "cache_creation_input_tokens"), cached = count(usage, "cache_read_input_tokens")
            if input + cached > 0 { session.context = input + cached }
            guard day >= since else { return }
            // One reply is logged several times, once per content block. The newest replaces what was counted before.
            let new = Usage(fresh: input + count(usage, "output_tokens"), cached: cached)
            if let old = replies[id.hashValue] { claude[old.day]?.add(old.usage, times: -1) }
            replies[id.hashValue] = (day, new)
            claude[day, default: Usage()].add(new)
            return
        }
        guard let payload = json["payload"] as? [String: Any] else { return }
        if let cwd = payload["cwd"] as? String { session.project = (cwd as NSString).lastPathComponent }
        guard payload["type"] as? String == "token_count" else { return }
        if let info = payload["info"] as? [String: Any], let last = info["last_token_usage"] as? [String: Any],
           let total = (info["total_token_usage"] as? [String: Any])?["total_tokens"] as? Int {
            session.context = count(last, "input_tokens")
            session.window = info["model_context_window"] as? Int
            // An unchanged total is a repeat sent only to refresh the limits.
            if codexTotals[file] != total, day >= since {
                let cached = count(last, "cached_input_tokens")
                codex[day, default: Usage()].add(Usage(fresh: count(last, "input_tokens") - cached + count(last, "output_tokens"), cached: cached))
            }
            codexTotals[file] = total
        }
        if let limit = (payload["rate_limits"] as? [String: Any])?["primary"] as? [String: Any],
           let percent = limit["used_percent"] as? Double, let resets = limit["resets_at"] as? Double, stamp >= codexLimit?.stamp ?? "" {
            codexLimit = Limit(percent: percent, resets: Date(timeIntervalSince1970: resets), stamp: stamp)
        }
    }
    private static let claudeMarks = [Data("\"usage\"".utf8)]
    private static let codexMarks = ["\"token_count\"", "\"session_meta\"", "\"turn_context\""].map { Data($0.utf8) }
}

/// What the view needs, without the bookkeeping.
struct AgentReport {
    var days: [AgentClient: [(day: Date, usage: Usage)]] = [:], latest: [AgentClient: AgentSession] = [:], limit: AgentTally.Limit?

    init(_ tally: AgentTally) {
        let dates = (0..<14).map { Calendar.current.date(byAdding: .day, value: $0, to: tally.since)! }
        days = [.claude: dates.map { ($0, tally.claude[$0] ?? Usage()) }, .codex: dates.map { ($0, tally.codex[$0] ?? Usage()) }]
        limit = tally.codexLimit
        for session in tally.sessions.values where !session.id.contains("/subagents/") && session.updated > latest[session.client]?.updated ?? .distantPast {
            latest[session.client] = session
        }
    }
}

final class Agents: ObservableObject {
    @Published var report: AgentReport?
    @Published var client = AgentClient.claude
    private let queue = DispatchQueue(label: "agents", qos: .utility)
    // Used only on queue.
    private var working = AgentTally(since: .distantPast), offsets: [String: UInt64] = [:]

    @MainActor func refresh() async {
        report = await withCheckedContinuation { done in queue.async { done.resume(returning: self.scan()) } }
    }

    private func scan() -> AgentReport {
        let since = Calendar.current.date(byAdding: .day, value: -13, to: Calendar.current.startOfDay(for: Date()))!
        if since != working.since { (working, offsets) = (AgentTally(since: since), [:]) }
        let home = FileManager.default.homeDirectoryForCurrentUser
        for (folder, isClaude) in [(".claude/projects", true), (".codex/sessions", false)] {
            let files = FileManager.default.enumerator(at: home.appendingPathComponent(folder), includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])
            while let url = files?.nextObject() as? URL {
                guard url.pathExtension == "jsonl", let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                      let changed = values.contentModificationDate, changed >= since, offsets[url.path] != UInt64(values.fileSize ?? 0) else { continue }
                do {
                    offsets[url.path] = try readLines(url, from: offsets[url.path] ?? 0) { working.read($0, file: url.path, isClaude: isClaude) }
                } catch { NSLog("FreeGlyph: skipped an agent log: \(error.localizedDescription)") }
                working.sessions[url.path]?.updated = changed
            }
        }
        return AgentReport(working)
    }
}

/// Calls `each` for every complete line after `offset` and returns where to resume.
func readLines(_ url: URL, from offset: UInt64, each: (Data) -> Void) throws -> UInt64 {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var position = try handle.seekToEnd() < offset ? 0 : offset // the file was replaced by a shorter one
    try handle.seek(toOffset: position)
    var pending = Data()
    while try autoreleasepool(invoking: {
        guard let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty else { return false }
        pending.append(chunk)
        var start = 0
        pending.withUnsafeBytes { bytes in
            while start < bytes.count, let end = memchr(bytes.baseAddress! + start, 10, bytes.count - start) {
                let length = end - UnsafeMutableRawPointer(mutating: bytes.baseAddress! + start)
                each(Data(bytes[start..<start + length]))
                start += length + 1
            }
        }
        position += UInt64(start)
        pending = Data(pending.dropFirst(start))
        return true
    }) {}
    return position
}
