import AppKit
import EventKit

func openPrivacySettings(_ pane: String) {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)")!)
}

final class Agenda: ObservableObject {
    @Published private(set) var events: [EKEvent] = []
    @Published private(set) var reminders: [EKReminder] = []
    @Published private(set) var day = Calendar.current.startOfDay(for: Date())
    private let store = EKEventStore()

    static func allowed(_ type: EKEntityType) -> Bool { EKEventStore.authorizationStatus(for: type) == .fullAccess }

    init() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in self?.load() }
    }

    func requestAccess(_ type: EKEntityType) {
        guard EKEventStore.authorizationStatus(for: type) == .notDetermined else {
            return openPrivacySettings(type == .event ? "Calendars" : "Reminders")
        }
        let done: EKEventStoreRequestAccessCompletionHandler = { [weak self] _, _ in
            DispatchQueue.main.async { self?.objectWillChange.send(); self?.load() }
        }
        if type == .event { store.requestFullAccessToEvents(completion: done) }
        else { store.requestFullAccessToReminders(completion: done) }
    }

    func load() {
        if Self.allowed(.event) {
            let end = Calendar.current.date(byAdding: .day, value: 1, to: day)!
            events = store.events(matching: store.predicateForEvents(withStart: day, end: end, calendars: nil))
                .sorted { $0.startDate < $1.startDate }
        }
        if Self.allowed(.reminder) {
            // Today also shows what's overdue and what has no date.
            let today = Calendar.current.isDateInToday(day), end = Calendar.current.date(byAdding: .day, value: 1, to: day)!
            let open = store.predicateForIncompleteReminders(withDueDateStarting: today ? nil : day, ending: today ? nil : end, calendars: nil)
            store.fetchReminders(matching: open) { [weak self] found in
                let sorted = (found ?? []).filter { ($0.dueDateComponents?.date ?? .distantPast) < end }.sorted {
                    ($0.dueDateComponents?.date ?? .distantFuture) < ($1.dueDateComponents?.date ?? .distantFuture)
                }
                DispatchQueue.main.async { self?.reminders = sorted }
            }
        }
    }

    func select(_ date: Date) { day = Calendar.current.startOfDay(for: date); load() }
    func move(_ days: Int) { select(Calendar.current.date(byAdding: .day, value: days, to: day)!) }

    func complete(_ reminder: EKReminder) {
        reminder.isCompleted = true
        do {
            try store.save(reminder, commit: true)
            reminders.removeAll { $0 === reminder }
        } catch {
            reminder.isCompleted = false
            NSSound.beep()
        }
    }
}

enum ShelfEntry: Hashable {
    case file(URL), link(URL), text(String)

    init?(stored: String) {
        if stored.hasPrefix("text:") { self = .text(String(stored.dropFirst(5))) }
        else if stored.hasPrefix("/") { self = .file(URL(fileURLWithPath: stored)) }
        else if let url = URL(string: stored), ["http", "https"].contains(url.scheme) { self = .link(url) }
        else { return nil }
    }
    var stored: String {
        switch self {
        case .file(let url): url.path
        case .link(let url): url.absoluteString
        case .text(let text): "text:" + text
        }
    }
    var name: String {
        switch self {
        case .file(let url): url.lastPathComponent
        case .link(let url): url.host() ?? url.absoluteString
        case .text(let text): text
        }
    }
    var url: URL? { switch self { case .file(let url), .link(let url): url; case .text: nil } }
    var image: URL? { if case .file(let url) = self, Convert.isImage(url) { url } else { nil } }
    var provider: NSItemProvider {
        switch self {
        case .file(let url): NSItemProvider(contentsOf: url) ?? NSItemProvider()
        case .link(let url): NSItemProvider(object: url as NSURL)
        case .text(let text): NSItemProvider(object: text as NSString)
        }
    }
}

/// Holds references to files, plus links and text. It never copies, moves or deletes a file.
final class Shelf: ObservableObject {
    @Published private(set) var entries: [ShelfEntry] = (UserDefaults.standard.stringArray(forKey: "shelf") ?? []).compactMap(ShelfEntry.init(stored:))
        .filter { if case .file(let url) = $0 { FileManager.default.fileExists(atPath: url.path) } else { true } } {
        didSet { UserDefaults.standard.set(entries.map(\.stored), forKey: "shelf") }
    }
    @Published private(set) var message = ""

    func add(_ entry: ShelfEntry) { if !entries.contains(entry) { entries.append(entry) } }
    func add(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, let entry = url.isFileURL ? .file(url) : ShelfEntry(stored: url.absoluteString) else { return }
                    DispatchQueue.main.async { self.add(entry) }
                }
            } else if provider.canLoadObject(ofClass: String.self) {
                _ = provider.loadObject(ofClass: String.self) { text, _ in
                    guard let text, !text.isEmpty else { return }
                    DispatchQueue.main.async { self.add(.text(text)) }
                }
            }
        }
        return !providers.isEmpty
    }

    /// Runs a conversion off the main thread and puts the new file on the shelf.
    func convert(_ work: @escaping () throws -> URL) {
        message = "Working"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result(catching: work)
            DispatchQueue.main.async {
                switch result {
                case .success(let url): self.add(.file(url)); self.message = "Saved in Pictures/FreeGlyph"
                case .failure(let error): self.message = error.localizedDescription
                }
            }
        }
    }
    /// Screenshots and downloads arrive by themselves, so only the newest few of them stay.
    func addAutomatically(_ url: URL) {
        add(.file(url))
        var arrived = (UserDefaults.standard.stringArray(forKey: "shelfArrived") ?? []).filter { path in path != url.path && entries.contains { $0.stored == path } } + [url.path]
        while arrived.count > 10 { let old = arrived.removeFirst(); entries.removeAll { $0.stored == old } }
        UserDefaults.standard.set(arrived, forKey: "shelfArrived")
    }
    /// Drops files that have been moved or deleted since.
    func prune() {
        let gone = entries.filter { if case .file(let url) = $0 { !FileManager.default.fileExists(atPath: url.path) } else { false } }
        if !gone.isEmpty { entries.removeAll(where: gone.contains) }
    }
    func remove(_ entry: ShelfEntry) { entries.removeAll { $0 == entry } }
    func clear() { entries = []; message = "" }
    func choose() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK { panel.urls.forEach { add(.file($0)) } }
    }
}

struct City: Codable, Identifiable {
    let id: Int, name: String, latitude: Double, longitude: Double
    let admin1: String?, country: String?
    var label: String { [name, admin1, country].compactMap { $0 }.joined(separator: ", ") }
}

/// Weather and city search from open-meteo.com. No key, and no location access.
final class Weather: ObservableObject {
    struct Forecast: Decodable {
        struct Now: Decodable { let temperature_2m: Double, apparent_temperature: Double, wind_speed_10m: Double, weather_code: Int, is_day: Int }
        struct Hours: Decodable { let time: [String], temperature_2m: [Double], weather_code: [Int], is_day: [Int] }
        struct Days: Decodable { let temperature_2m_max: [Double], temperature_2m_min: [Double] }
        struct Units: Decodable { let wind_speed_10m: String }
        let current: Now, hourly: Hours, daily: Days, current_units: Units
    }
    @Published private(set) var forecast: Forecast?
    @Published private(set) var message = ""
    @Published private(set) var results: [City] = []
    @Published var query = ""
    @Published private(set) var city: City? = UserDefaults.standard.data(forKey: "city")
        .flatMap { try? JSONDecoder().decode(City.self, from: $0) }
    private var loaded = Date.distantPast

    func choose(_ city: City) {
        self.city = city
        UserDefaults.standard.set(try? JSONEncoder().encode(city), forKey: "city")
        reload()
        results = []
        query = ""
    }
    func reload() { forecast = nil; loaded = .distantPast }

    /// Runs as you type. The view cancels it at the next letter, so only a pause reaches the network.
    @MainActor func search() async {
        struct Reply: Decodable { let results: [City]? }
        let query = query.trimmingCharacters(in: .whitespaces)
        guard query.count > 1 else { results = []; message = ""; return }
        do {
            try await Task.sleep(for: .seconds(0.3))
            let reply: Reply = try await getJSON("https://geocoding-api.open-meteo.com/v1/search", ["name": query, "count": "5"])
            results = reply.results ?? []
            message = results.isEmpty ? "No city found" : ""
        } catch { if !Task.isCancelled { results = []; message = "City search is unavailable. Check your connection." } }
    }

    @MainActor func load() async {
        guard let city, Date().timeIntervalSince(loaded) > 1800 else { return }
        do {
            let reply: Forecast = try await getJSON("https://api.open-meteo.com/v1/forecast", [
                "latitude": String(city.latitude), "longitude": String(city.longitude),
                "current": "temperature_2m,apparent_temperature,wind_speed_10m,weather_code,is_day", "daily": "temperature_2m_max,temperature_2m_min", "forecast_days": "1", "hourly": "temperature_2m,weather_code,is_day",
                "forecast_hours": "6", "timezone": "auto",
                "temperature_unit": Prefs.shared.fahrenheit ? "fahrenheit" : "celsius",
                "wind_speed_unit": Locale.current.measurementSystem == .metric ? "kmh" : "mph",
            ])
            guard city.id == self.city?.id else { return }
            forecast = reply
            loaded = Date()
            message = ""
        } catch { message = "Weather is unavailable" }
    }
}

