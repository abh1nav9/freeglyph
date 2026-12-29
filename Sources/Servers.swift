import AppKit

/// A program of yours that is listening for connections.
struct Server: Identifiable, Equatable {
    let pid: Int32, port: Int, name: String, folder: String, started: Date
    let shared: Bool // reachable from other devices on the network
    var id: String { "\(pid):\(port)" }
    /// Databases don't speak HTTP, so there is nothing to open in a browser.
    var web: Bool { !["postgres", "mysqld", "mongod", "redis-server", "memcached"].contains(name) }
    var url: URL { URL(string: "http://localhost:\(port)")! }
}

final class Servers: ObservableObject {
    @Published private(set) var list: [Server]?
    @Published private(set) var stopping: [String: Date] = [:]

    @MainActor func refresh() async {
        let found = await Task.detached(priority: .utility) { Self.scan() }.value
        if found != list { list = found }
        stopping = stopping.filter { id, _ in found.contains { $0.id == id } }
    }

    /// Asks the program to quit. If it is still there after 3 seconds, a second press ends it for good.
    func stop(_ server: Server) {
        guard Self.start(server.pid) == server.started else { return } // the number may belong to another program by now
        let force = stuck(server)
        kill(server.pid, force ? SIGKILL : SIGTERM)
        stopping[server.id] = Date()
    }
    func stuck(_ server: Server) -> Bool { stopping[server.id].map { -$0.timeIntervalSinceNow > 3 } ?? false }

    static func scan() -> [Server] {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-nP", "-iTCP", "-sTCP:LISTEN", "-a", "-u", "\(getuid())", "-Fpn"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil, let data = try? pipe.fileHandleForReading.readToEnd() else { return [] }
        return parseListeners(String(decoding: data, as: UTF8.self)).compactMap { found -> Server? in
            var buffer = [CChar](repeating: 0, count: 4096)
            guard proc_pidpath(found.pid, &buffer, 4096) > 0, let started = start(found.pid) else { return nil }
            let path = String(cString: buffer)
            guard isDeveloperTool(path) else { return nil }
            return Server(pid: found.pid, port: found.port, name: path.contains("Docker.app") ? "Docker" : (path as NSString).lastPathComponent, folder: folder(found.pid), started: started, shared: found.shared)
        }.sorted { ($0.port, $0.pid) < ($1.port, $1.pid) }
    }

    /// Leaves out macOS itself and ordinary apps, which also listen on ports.
    static func isDeveloperTool(_ path: String) -> Bool {
        if ["/System/", "/usr/libexec/", "/usr/sbin/"].contains(where: path.hasPrefix) { return false }
        return !path.contains(".app/") || path.contains("/Python.app/") || path.contains("/Docker.app/")
    }

    private static func start(_ pid: Int32) -> Date? {
        var info = proc_bsdinfo()
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1e6)
    }
    private static func folder(_ pid: Int32) -> String {
        var info = proc_vnodepathinfo()
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, Int32(MemoryLayout<proc_vnodepathinfo>.size)) > 0 else { return "" }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return path == "/" || path == NSHomeDirectory() ? "" : (path as NSString).lastPathComponent
    }
}

/// Reads `lsof -Fpn`: a "p" line per program, then an "n" line per address. IPv4 and IPv6 count once.
func parseListeners(_ text: String) -> [(pid: Int32, port: Int, shared: Bool)] {
    var pid: Int32 = 0, found: [(pid: Int32, port: Int, shared: Bool)] = []
    for line in text.split(separator: "\n") {
        if line.first == "p" { pid = Int32(line.dropFirst()) ?? 0 }
        guard line.first == "n", pid > 0, let colon = line.lastIndex(of: ":"), let port = Int(line[line.index(after: colon)...]) else { continue }
        let host = line[..<colon].dropFirst(), shared = !["127.0.0.1", "[::1]", "localhost"].contains(String(host))
        if let index = found.firstIndex(where: { $0.pid == pid && $0.port == port }) { if shared { found[index].shared = true } } else { found.append((pid, port, shared)) }
    }
    return found
}
