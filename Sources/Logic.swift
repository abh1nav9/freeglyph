import Foundation

struct LyricLine: Equatable { let time: Double; let text: String }

/// Parses synced lyrics: "[mm:ss.xx] text", with one or more stamps per line.
func parseLRC(_ source: String) -> [LyricLine] {
    let stamp = #/\[(\d+):(\d+(?:\.\d+)?)\]/#
    return source.split(whereSeparator: \.isNewline).flatMap { line -> [LyricLine] in
        let text = line.replacing(stamp, with: "").trimmingCharacters(in: .whitespaces)
        return line.matches(of: stamp).compactMap { match in
            guard let minutes = Double(match.1), let seconds = Double(match.2) else { return nil }
            return LyricLine(time: minutes * 60 + seconds, text: text)
        }
    }.sorted { $0.time < $1.time }
}

func clock(_ seconds: Double) -> String {
    guard seconds.isFinite else { return "0:00" }
    let s = max(0, Int(seconds))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                     : String(format: "%d:%02d", s / 60, s % 60)
}

/// Saved order first, then anything the saved order doesn't know about, such as tabs added by an update.
func orderedTabs(_ saved: String) -> [Tab] {
    let known = saved.split(separator: ",").compactMap { Tab(rawValue: String($0)) }
    return (known + Tab.allCases).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
}

/// "Music+Calendar,Timer" to [[.music, .agenda], [.timer]]. Falls back to the defaults, so there is always a layout.
func parseLayouts(_ text: String) -> [[Tab]] {
    let layouts = text.split(separator: ",").compactMap { part -> [Tab]? in
        let tabs = part.split(separator: "+").compactMap { Tab(rawValue: String($0)) }.filter { !$0.wide }
        return tabs.isEmpty ? nil : tabs.count > 1 && tabs[0] != tabs[1] ? Array(tabs.prefix(2)) : [tabs[0]]
    }
    return layouts.isEmpty ? [[.music, .agenda], [.music, .weather], [.timer, .mirror]] : layouts
}

/// How many characters of a line to light up. Most lyrics only time whole lines, so this spreads the characters
/// evenly at singing speed, or faster when the next line comes sooner.
func sungCharacters(in text: String, start: Double, next: Double?, at time: Double) -> Int {
    guard time > start, !text.isEmpty else { return 0 }
    let length = min(Double(text.count) * 0.09, max(0.1, (next ?? .infinity) - start))
    return min(text.count, Int(Double(text.count) * (time - start) / length))
}

func weatherText(_ code: Int) -> String {
    switch code {
    case 0: "Clear"
    case 1: "Mostly clear"
    case 2: "Partly cloudy"
    case 3: "Cloudy"
    case 45, 48: "Fog"
    case 51...57: "Drizzle"
    case 71...77, 85, 86: "Snow"
    case 95...: "Thunderstorm"
    default: "Rain"
    }
}

func byteText(_ bytes: Double) -> String { Int64(bytes).formatted(.byteCount(style: .memory, spellsOutZero: false)) }

/// "5, 10, x" to [5, 10]. At most six fit in the panel.
func timerPresets(_ text: String) -> [Int] {
    Array(text.split { !$0.isNumber }.compactMap { Int($0) }.filter { (1...1440).contains($0) }
        .reduce(into: [Int]()) { if !$0.contains($1) { $0.append($1) } }.prefix(6))
}

/// WMO weather code to SF Symbol.
func weatherSymbol(_ code: Int, day: Bool) -> String {
    switch code {
    case 0, 1: day ? "sun.max.fill" : "moon.stars.fill"
    case 2: day ? "cloud.sun.fill" : "cloud.moon.fill"
    case 3: "cloud.fill"
    case 45, 48: "cloud.fog.fill"
    case 71...77, 85, 86: "cloud.snow.fill"
    case 95...: "cloud.bolt.rain.fill"
    default: "cloud.rain.fill"
    }
}

/// First video-call link in an event's text. Only known hosts, because invitations come from other people.
func meetingLink(in text: String) -> URL? {
    let hosts = ["zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com"]
    let links = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        .matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url)
    return links?.first { url in
        url.scheme == "https" && hosts.contains { url.host() == $0 || url.host()?.hasSuffix("." + $0) == true }
    }
}

/// GET with "+" escaped, since servers read a bare "+" in a query as a space.
func getData(_ base: String, _ query: [String: String]) async throws -> Data {
    var parts = URLComponents(string: base)!
    parts.queryItems = query.map { URLQueryItem(name: $0, value: $1) }
    parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
    var request = URLRequest(url: parts.url!, timeoutInterval: 15)
    request.setValue("FreeGlyph/1.0", forHTTPHeaderField: "User-Agent")
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
    return data
}
func getJSON<T: Decodable>(_ base: String, _ query: [String: String]) async throws -> T { try JSONDecoder().decode(T.self, from: await getData(base, query)) }

/// True when the battery has just fallen to 20% or 10%.
func batteryWarning(from before: Double?, to now: Double) -> Bool { [0.2, 0.1].contains { (before ?? 1) > $0 && now <= $0 } }

/// "Sam's AirPods Pro" to its symbol and model.
func headphoneKind(_ name: String) -> (symbol: String, name: String) {
    for (model, symbol) in [("AirPods Max", "airpodsmax"), ("AirPods Pro", "airpodspro"), ("AirPods", "airpods"), ("Beats", "beats.headphones")] where name.localizedCaseInsensitiveContains(model) {
        return (symbol, model)
    }
    return ("headphones", name)
}

/// Battery level from `system_profiler SPBluetoothDataType -json`: the lower of the two earbuds, or the only one there is.
func headphoneLevel(_ report: Data, address: String) -> Double? {
    let json = (try? JSONSerialization.jsonObject(with: report)) as? [String: Any]
    let connected = (json?["SPBluetoothDataType"] as? [[String: Any]] ?? []).flatMap { $0["device_connected"] as? [[String: [String: Any]]] ?? [] }.flatMap(\.values)
    let wanted = address.replacingOccurrences(of: "-", with: ":").uppercased()
    guard let device = connected.first(where: { ($0["device_address"] as? String)?.uppercased() == wanted }) else { return nil }
    return ["Left", "Right", "Main"].compactMap { (device["device_batteryLevel" + $0] as? String).flatMap { Double($0.dropLast()) } }.min().map { $0 / 100 }
}
