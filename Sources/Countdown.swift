import AppKit
import Combine

/// The timer and the stopwatch. `Focus` runs its own.
final class Countdown: ObservableObject {
    enum Mode: String, CaseIterable { case timer = "Timer", stopwatch = "Stopwatch", focus = "Focus" }
    enum Unit: Double, CaseIterable {
        case hour = 3600, minute = 60, second = 1
        var label: String { self == .hour ? "Hr" : self == .minute ? "Min" : "Sec" }
        var count: Int { self == .hour ? 24 : 60 }
    }
    @Published var mode = Mode.timer
    @Published var unit = Unit.minute
    @Published private(set) var length = 900.0 // what the dial is set to
    @Published private(set) var end: Date? // set while the timer runs
    @Published private(set) var pausedAt: Double? // seconds left while paused
    @Published private(set) var watchStart: Date? // set while the stopwatch runs
    @Published private(set) var watchBefore = 0.0 // seconds from earlier runs
    private(set) var total = 900.0
    private var timer: Timer?
    var onFinish: () -> Void = {}

    var timerActive: Bool { end != nil || pausedAt != nil }
    var active: Bool { timerActive || watchStart != nil }
    var left: Double { end.map { max(0, $0.timeIntervalSinceNow) } ?? pausedAt ?? length }
    var elapsed: Double { watchBefore + (watchStart.map { -$0.timeIntervalSinceNow } ?? 0) }
    var shown: Double { mode == .timer ? left.rounded(.up) : elapsed }

    func start(seconds: Double) { total = seconds; length = seconds; pausedAt = nil; mode = .timer; schedule(seconds) }
    func add(seconds: Double) { if timerActive { total += seconds; if end != nil { schedule(left + seconds) } else { pausedAt = left + seconds } } }
    func pause() { let now = left; timer?.invalidate(); end = nil; pausedAt = now }
    func resume() { if let pausedAt { self.pausedAt = nil; schedule(pausedAt) } }
    func stop() { timer?.invalidate(); end = nil; pausedAt = nil }

    func toggleWatch() {
        if watchStart != nil { watchBefore = elapsed; watchStart = nil } else { watchStart = Date() }
    }
    func resetWatch() { watchBefore = 0; watchStart = watchStart == nil ? nil : Date() }

    /// Turns the dial by whole units, wrapping only the unit being set: 59 min + 1 is 0 min, not an hour.
    func turn(_ steps: Int) {
        guard mode == .timer, !timerActive else { return }
        let value = Int(length / unit.rawValue) % unit.count
        let next = ((value + steps) % unit.count + unit.count) % unit.count
        length += Double(next - value) * unit.rawValue
    }

    private func schedule(_ seconds: Double) {
        timer?.invalidate()
        let date = Date().addingTimeInterval(seconds)
        end = date
        let timer = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in
            self?.end = nil
            NSSound(named: "Glass")?.play()
            self?.onFinish()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}

/// Work and break sessions in sets of four. Breaks start by themselves; work waits for you to come back.
final class Focus: ObservableObject {
    enum Phase { case work, rest }
    static let set = 4
    let clock = Countdown()
    @Published private(set) var phase = Phase.work
    @Published private(set) var done = 0 // work sessions finished in this set
    var onFinish: () -> Void = {}
    private var forward: AnyCancellable?

    init() {
        forward = clock.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
        clock.onFinish = { [weak self] in self?.next(); self?.onFinish() }
    }

    var minutes: Int {
        let prefs = Prefs.shared
        return phase == .work ? prefs.focusMinutes : done == Self.set ? prefs.breakMinutes * 3 : prefs.breakMinutes
    }
    var shown: Double { clock.timerActive ? clock.shown : Double(minutes) * 60 }
    var label: String {
        if clock.timerActive { return phase == .work ? "Focusing" : done == Self.set ? "Long break" : "Take a break" }
        return done == 0 ? "\(minutes) min focus" : "Ready to focus?"
    }
    func start() { clock.start(seconds: Double(minutes) * 60) }
    func skip() { clock.stop(); next() }
    func reset() { clock.stop(); (phase, done) = (.work, 0) }

    private func next() {
        if phase == .work { (phase, done) = (.rest, done + 1); start() }
        else { (phase, done) = (.work, done % Self.set) }
    }
}
