import AppKit

/// Something Claude Code or Codex wants you to know.
struct AgentAlert: Identifiable, Equatable {
    let id: String // the session
    let client: AgentClient, project: String, waiting: Bool, app: String?, transcript: String?, date: Date
    var title: String { waiting ? "\(client.short) needs you" : "\(client.short) finished" }
    /// An answered request goes away by itself: the agent carries on writing its log.
    var answered: Bool {
        guard waiting, let transcript, let changed = (try? FileManager.default.attributesOfItem(atPath: transcript))?[.modificationDate] as? Date else { return false }
        return changed > date.addingTimeInterval(3)
    }

    /// `name` is the file name the hook made: "claude.x1Y2.com.apple.Terminal.json".
    init?(_ data: Data, name: String, date: Date = Date()) {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let session = json["session_id"] as? String,
              let event = json["hook_event_name"] as? String, ["Stop", "PermissionRequest", "Notification"].contains(event) else { return nil }
        let parts = name.split(separator: "."), app = parts.dropFirst(2).dropLast().joined(separator: ".")
        id = session
        client = parts.first == "codex" ? .codex : .claude
        project = ((json["cwd"] as? String ?? "") as NSString).lastPathComponent
        waiting = event != "Stop"
        self.app = app.isEmpty || app == "none" ? nil : app
        transcript = json["transcript_path"] as? String
        self.date = date
    }
}
extension AgentClient {
    var short: String { self == .claude ? "Claude" : "Codex" }
}

/// Agents report through hooks: a command they run that leaves a small file here. Nothing runs when the app is closed.
final class AgentAlerts: ObservableObject {
    @Published private(set) var alerts: [AgentAlert] = [] // newest first, one per session
    var onAlert: (AgentAlert) -> Void = { _ in }
    private var watch: FolderWatch?
    private let folder: URL
    init(folder: URL = .applicationSupportDirectory.appending(path: "FreeGlyph/Agents")) { self.folder = folder }

    func start() {
        stop() // clears what a crash left behind
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
        catch { return NSLog("FreeGlyph: agent alerts unavailable: \(error.localizedDescription)") }
        watch = FolderWatch(folder) { [weak self] in self?.check() }
    }
    /// Without the folder the hooks do nothing.
    func stop() { watch = nil; try? FileManager.default.removeItem(at: folder) }

    private func check() {
        for url in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where url.pathExtension == "json" {
            defer { try? FileManager.default.removeItem(at: url) }
            guard let data = try? Data(contentsOf: url), let alert = AgentAlert(data, name: url.lastPathComponent) else { continue }
            receive(alert)
        }
    }
    func receive(_ alert: AgentAlert) {
        let before = alerts.first { $0.id == alert.id }
        alerts = Array(([alert] + alerts.filter { $0.id != alert.id }).prefix(8))
        // Claude reports one request twice when it stays unanswered.
        if alert.waiting, let before, before.waiting, alert.date.timeIntervalSince(before.date) < 30 { return }
        onAlert(alert)
    }
    func dismiss(_ alert: AgentAlert) { alerts.removeAll { $0.id == alert.id } }
    func open(_ alert: AgentAlert) {
        dismiss(alert)
        if let app = alert.app.flatMap({ NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }) { app.activate(options: .activateAllWindows) }
    }
    func refresh() { if alerts.contains(where: \.answered) { alerts.removeAll(where: \.answered) } }
}

/// Adds or removes FreeGlyph's own entries in an agent's hook settings, leaving everything else in the file as it was.
enum AgentHooks {
    struct Failure: LocalizedError { let errorDescription: String? }
    private static let mark = "FreeGlyph/Agents"

    static func file(_ client: AgentClient, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appending(path: client == .claude ? ".claude/settings.json" : ".codex/hooks.json").resolvingSymlinksInPath() // so a linked dotfile stays a link
    }

    /// Leaves the event in the folder if the app is running, and never prints or fails, so it can't affect the agent.
    static func command(_ client: AgentClient) -> String {
        let name = client == .claude ? "claude" : "codex"
        return #"d="$HOME/Library/Application Support/\#(mark)"; if [ -d "$d" ]; then f=$(mktemp "$d/\#(name).XXXXXX") && cat > "$f" && mv "$f" "$f.${__CFBundleIdentifier:-none}.json"; fi 2>/dev/null; exit 0"#
    }

    static func connected(_ client: AgentClient, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        (try? String(contentsOf: file(client, home: home), encoding: .utf8))?.replacingOccurrences(of: "\\/", with: "/").contains(mark) == true
    }

    static func set(_ client: AgentClient, on: Bool, home: URL = FileManager.default.homeDirectoryForCurrentUser) throws {
        let file = file(client, home: home), exists = FileManager.default.fileExists(atPath: file.path)
        guard on || exists else { return }
        guard FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path) else { throw Failure(errorDescription: "\(client.rawValue) isn't set up on this Mac.") }
        let old = exists ? try Data(contentsOf: file) : nil
        guard var root = old.map({ (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }) ?? [:] else {
            throw Failure(errorDescription: "\(file.lastPathComponent) isn't valid JSON, so it was left unchanged.")
        }
        guard var hooks = (root["hooks"] ?? [String: Any]()) as? [String: Any] else { throw Failure(errorDescription: "The hooks in \(file.lastPathComponent) have an unknown form, so it was left unchanged.") }

        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            let kept = groups.compactMap { group -> [String: Any]? in
                guard let entries = group["hooks"] as? [[String: Any]] else { return group }
                let others = entries.filter { ($0["command"] as? String)?.contains(mark) != true }
                if others.count == entries.count { return group }
                var group = group
                group["hooks"] = others
                return others.isEmpty ? nil : group
            }
            hooks[event] = kept.isEmpty && !groups.isEmpty ? nil : kept
        }
        if on {
            let entry: [String: Any] = ["type": "command", "command": command(client), "timeout": 5]
            var events: [(String, String?)] = [("Stop", nil), ("PermissionRequest", nil)]
            if client == .claude { events.append(("Notification", "permission_prompt|elicitation_dialog|elicitation_url_dialog|agent_needs_input")) }
            for (event, matcher) in events {
                var group: [String: Any] = ["hooks": [entry]]
                group["matcher"] = matcher
                hooks[event] = (hooks[event] as? [[String: Any]] ?? []) + [group]
            }
        }
        root["hooks"] = hooks.isEmpty ? nil : hooks
        let access = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.posixPermissions] ?? 0o600
        func save(_ data: Data, _ url: URL) throws {
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: access], ofItemAtPath: url.path)
        }
        if let old, on, !connected(client, home: home) { try save(old, file.appendingPathExtension("before-freeglyph")) }
        try save(JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys]), file)
    }
}
