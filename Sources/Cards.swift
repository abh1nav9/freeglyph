import AVFoundation
import EventKit
import SwiftUI

struct AgendaCard: View {
    @ObservedObject var agenda: Agenda
    private let calendar = Calendar.current
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(agenda.day, format: .dateTime.day()).font(.system(size: 28, weight: .medium, design: .rounded))
                VStack(alignment: .leading, spacing: 0) {
                    Text(agenda.day, format: .dateTime.weekday(.wide)).font(.system(size: 12, weight: .semibold))
                    Text(agenda.day, format: .dateTime.month(.abbreviated).year()).font(.system(size: 11)).foregroundStyle(Theme.dim)
                }
                Spacer()
                if !calendar.isDateInToday(agenda.day) { Button("Today") { agenda.select(Date()) }.buttonStyle(PillStyle()) }
                CircleButton(label: "Previous day", symbol: "chevron.left", size: 22) { agenda.move(-1) }
                CircleButton(label: "Next day", symbol: "chevron.right", size: 22) { agenda.move(1) }
            }
            HStack(spacing: 0) { ForEach(-2..<3, id: \.self, content: day) }
            Rectangle().fill(.white.opacity(0.15)).frame(height: 1)
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 8) {
                    if Agenda.allowed(.event) { ForEach(agenda.events, id: \.self, content: event) } else { access("See your events here", .event) }
                    if Agenda.allowed(.reminder) { ForEach(agenda.reminders, id: \.calendarItemIdentifier, content: reminder) } else { access("Tick off reminders here", .reminder) }
                    if Agenda.allowed(.event), Agenda.allowed(.reminder), agenda.events.isEmpty, agenda.reminders.isEmpty {
                        Text("Nothing planned").font(.system(size: 12)).foregroundStyle(Theme.dim)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear { agenda.select(Date()) }
    }

    private func day(_ offset: Int) -> some View {
        let date = calendar.date(byAdding: .day, value: offset, to: agenda.day)!, selected = offset == 0
        return Button { agenda.select(date) } label: {
            VStack(spacing: 1) {
                Text(date, format: .dateTime.weekday(.abbreviated)).font(.system(size: 10))
                Text(date, format: .dateTime.day()).font(.system(size: 13, weight: .semibold))
            }
            .frame(width: 38, height: 34).foregroundStyle(selected ? .black : .white).background(.white.opacity(selected ? 1 : 0), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(Text(date, format: .dateTime.weekday(.wide).day().month(.wide))).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func event(_ event: EKEvent) -> some View {
        HStack(spacing: 8) {
            Capsule().fill(Color(nsColor: event.calendar?.color ?? .systemGray)).frame(width: 3, height: 26)
            Text(event.title ?? "Untitled").font(.system(size: 13, weight: .medium)).lineLimit(2)
            Spacer(minLength: 4)
            if let link = meetingLink(in: [event.url?.absoluteString, event.location, event.notes].compactMap { $0 }.joined(separator: "\n")) {
                Button("Join") { NSWorkspace.shared.open(link) }.buttonStyle(PillStyle())
            }
            VStack(alignment: .trailing, spacing: 1) {
                if event.isAllDay { Text("All day") } else {
                    Text(event.startDate, format: .dateTime.hour().minute())
                    Text(event.endDate, format: .dateTime.hour().minute()).foregroundStyle(Theme.dim)
                }
            }
            .font(.system(size: 11)).monospacedDigit().fixedSize()
        }
    }
    private func reminder(_ reminder: EKReminder) -> some View {
        HStack(spacing: 2) {
            IconButton(label: "Complete \(reminder.title ?? "reminder")", symbol: "circle", size: 12, inset: 8) { agenda.complete(reminder) }
            Text(reminder.title ?? "Untitled").font(.system(size: 13)).lineLimit(1)
        }
    }
    private func access(_ text: String, _ type: EKEntityType) -> some View {
        HStack {
            Text(text).font(.system(size: 12)).foregroundStyle(Theme.dim)
            Spacer()
            Button("Allow") { agenda.requestAccess(type) }.buttonStyle(PillStyle()).accessibilityLabel("Allow access: \(text)")
        }
    }
}

struct WeatherCard: View {
    @ObservedObject var weather: Weather
    let chooseCity: () -> Void
    @StateObject private var details = Flag()
    var body: some View {
        Group {
            if let city = weather.city {
                if let forecast = weather.forecast { content(city, forecast) }
                else if weather.message.isEmpty { ProgressView().controlSize(.small) }
                else { EmptyState(symbol: "wifi.slash", title: weather.message, detail: "Check your connection, then try again.", button: ("Try Again", { Task { await weather.load() } })) }
            } else {
                EmptyState(symbol: "cloud.sun", title: "Where are you?", detail: "Pick a city. Your location is never read.", button: ("Choose a City", chooseCity))
            }
        }
        .task(id: "\(weather.city?.id ?? 0)\(weather.forecast == nil)") { await weather.load() }
    }

    private func content(_ city: City, _ forecast: Weather.Forecast) -> some View {
        let now = forecast.current, hours = forecast.hourly
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    Button(action: chooseCity) { Label(city.name, systemImage: "chevron.down").labelStyle(TrailingIcon()).font(.system(size: 12, weight: .semibold)).lineLimit(1) }
                        .buttonStyle(.plain).help("Change city")
                    Button { details.on.toggle() } label: {
                        Text(degrees(now.temperature_2m)).font(.system(size: 38, weight: .medium, design: .rounded)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help("Show the day's range and wind")
                    if details.on, let high = forecast.daily.temperature_2m_max.first, let low = forecast.daily.temperature_2m_min.first {
                        Text("High \(degrees(high)), low \(degrees(low))").font(.system(size: 12, weight: .medium))
                        Text("Wind \(Int(now.wind_speed_10m.rounded())) \(forecast.current_units.wind_speed_10m)").font(.system(size: 11)).foregroundStyle(Theme.dim)
                    } else {
                        Text(weatherText(now.weather_code)).font(.system(size: 12, weight: .medium))
                        Text("Feels like \(degrees(now.apparent_temperature))").font(.system(size: 11)).foregroundStyle(Theme.dim)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    HStack(spacing: 4) {
                        Link("Open-Meteo", destination: URL(string: "https://open-meteo.com/")!).font(.system(size: 10)).foregroundStyle(Theme.dim)
                        IconButton(label: "Refresh", symbol: "arrow.clockwise", size: 11, inset: 9) { weather.reload() }
                    }
                    Image(systemName: weatherSymbol(now.weather_code, day: now.is_day == 1)).symbolRenderingMode(.multicolor).font(.system(size: 42)).accessibilityHidden(true)
                }
            }
            Spacer(minLength: 0)
            Rectangle().fill(.white.opacity(0.15)).frame(height: 1)
            HStack(spacing: 0) {
                ForEach(Array(zip(hours.time, zip(hours.temperature_2m, zip(hours.weather_code, hours.is_day)))).dropFirst(), id: \.0) { time, hour in
                    VStack(spacing: 4) {
                        Text(time.suffix(5)).font(.system(size: 10)).foregroundStyle(Theme.dim)
                        Image(systemName: weatherSymbol(hour.1.0, day: hour.1.1 == 1)).symbolRenderingMode(.multicolor).font(.system(size: 13)).frame(height: 16).accessibilityLabel(weatherText(hour.1.0))
                        Text(degrees(hour.0)).font(.system(size: 12, weight: .medium))
                    }
                    .monospacedDigit().frame(maxWidth: .infinity)
                }
            }
        }
        .padding(12)
        .background(LinearGradient(colors: sky(now), startPoint: .topTrailing, endPoint: .bottomLeading), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
    private func sky(_ now: Weather.Forecast.Now) -> [Color] {
        let top: Color = now.is_day == 0 ? .indigo : now.weather_code <= 2 ? .cyan : .gray
        return [top.opacity(0.45), top.opacity(0.08)]
    }
    private func degrees(_ value: Double) -> String { "\(Int(value.rounded()))°" }
}

struct TrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 4) { configuration.title; configuration.icon.imageScale(.small) } }
}

// MARK: Timer

struct TimerCard: View {
    @ObservedObject var countdown: Countdown
    @ObservedObject var focus: Focus
    @ObservedObject var prefs = Prefs.shared
    var body: some View {
        let timer = countdown.mode == .timer, focusing = countdown.mode == .focus, color = focusing ? focus.color : timer ? Theme.violet : Theme.aqua
        let running = focusing ? focus.clock.end != nil : timer ? countdown.end != nil : countdown.watchStart != nil
        let unit = focusing ? Countdown.Unit.minute : countdown.unit
        TimelineView(.animation(minimumInterval: 0.25, paused: !running)) { _ in
            let shown = focusing ? focus.shown : countdown.shown
            HStack(spacing: 6) {
                Dial(value: shown / unit.rawValue, count: unit.count, color: color)
                    .frame(width: 104).overlay { DialInput(turn: countdown.turn) }
                    .accessibilityElement().accessibilityLabel("Dial, \(unit.label)").accessibilityValue(clock(shown))
                    .accessibilityAdjustableAction { countdown.turn($0 == .increment ? 1 : -1) }
                VStack(spacing: 9) {
                    HStack(spacing: 12) { ForEach(Countdown.Mode.allCases, id: \.self) { mode($0, color) } }
                    if timer && !countdown.timerActive {
                        HStack(spacing: 2) { ForEach(Countdown.Unit.allCases, id: \.self) { self.unit($0, color) } }
                    } else if focusing {
                        HStack(spacing: 8) {
                            Text(focus.label).font(.system(size: 12, weight: .medium)).foregroundStyle(color)
                            HStack(spacing: 4) { ForEach(0..<Focus.set, id: \.self) { Circle().fill($0 < focus.done ? color : .white.opacity(0.25)).frame(width: 6, height: 6) } }
                                .accessibilityElement().accessibilityLabel("\(focus.done) of \(Focus.set) sessions done")
                        }
                        .frame(height: 22)
                    } else { Text(timer ? "Remaining" : "Elapsed").font(.system(size: 12, weight: .medium)).foregroundStyle(color).frame(height: 22) }
                    Text(clock(shown)).font(.system(size: 26, weight: .medium, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity).frame(height: 42).background(.white.opacity(0.1), in: Capsule())
                    HStack(spacing: 8) { if focusing { focusButtons(running, color) } else { buttons(timer, running, color) } }
                }
            }
        }
    }

    @ViewBuilder private func buttons(_ timer: Bool, _ running: Bool, _ color: Color) -> some View {
        if timer && !countdown.timerActive {
            Menu { ForEach(timerPresets(prefs.timerPresets), id: \.self) { m in Button("\(m) min") { countdown.start(seconds: Double(m) * 60) } } }
            label: { Image(systemName: "ellipsis") }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).frame(width: 30, height: 30).background(.white.opacity(0.12), in: Circle()).help("Presets").accessibilityLabel("Presets")
            main("Start", "play.fill", color) { countdown.start(seconds: countdown.length) }.disabled(countdown.length < 1).opacity(countdown.length < 1 ? 0.4 : 1)
        } else if timer {
            Button("+1 min") { countdown.add(seconds: 60) }.buttonStyle(PillStyle())
            main(running ? "Pause" : "Resume", running ? "pause.fill" : "play.fill", color, running ? countdown.pause : countdown.resume)
            CircleButton(label: "Cancel timer", symbol: "xmark", action: countdown.stop)
        } else {
            CircleButton(label: "Reset stopwatch", symbol: "arrow.counterclockwise", action: countdown.resetWatch)
            main(running ? "Pause" : "Start", running ? "pause.fill" : "play.fill", color, countdown.toggleWatch)
        }
    }
    @ViewBuilder private func focusButtons(_ running: Bool, _ color: Color) -> some View {
        if focus.clock.timerActive {
            CircleButton(label: focus.phase == .work ? "Skip to the break" : "Skip the break", symbol: "forward.end.fill", action: focus.skip)
            main(running ? "Pause" : "Resume", running ? "pause.fill" : "play.fill", color, running ? focus.clock.pause : focus.clock.resume)
            CircleButton(label: "End focus", symbol: "xmark", action: focus.reset)
        } else {
            if focus.done > 0 { CircleButton(label: "Start the set again", symbol: "arrow.counterclockwise", action: focus.reset) }
            main("Start", "play.fill", color, focus.start)
        }
    }
    private func main(_ label: String, _ symbol: String, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: symbol).font(.system(size: 13, weight: .semibold)).lineLimit(1).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 32).background(color, in: Capsule())
        }
        .buttonStyle(.plain)
    }
    private func mode(_ mode: Countdown.Mode, _ color: Color) -> some View {
        let selected = countdown.mode == mode
        return Button { countdown.mode = mode } label: {
            Text(mode.rawValue).font(.system(size: 12, weight: .semibold)).foregroundStyle(selected ? .white : Theme.dim).padding(.bottom, 3)
                .overlay(alignment: .bottom) { if selected { Rectangle().fill(color).frame(height: 2) } }
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func unit(_ unit: Countdown.Unit, _ color: Color) -> some View {
        let selected = countdown.unit == unit
        return Button { countdown.unit = unit } label: {
            Text(unit.label).font(.system(size: 12, weight: .medium)).foregroundStyle(selected ? color : Theme.dim).padding(.horizontal, 9).frame(height: 22).background(color.opacity(selected ? 0.25 : 0), in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension Focus { var color: Color { phase == .work ? Theme.orange : Theme.blue } }

/// Part of a wheel seen from the side. The value sits at the pointer, larger numbers above it.
struct Dial: View {
    let value: Double, count: Int, color: Color
    var body: some View {
        Canvas { context, size in
            let radius = size.height * 0.72, center = CGPoint(x: size.width * 0.42 + radius, y: size.height / 2)
            func point(_ step: Double, _ r: Double) -> CGPoint { // steps of 6 degrees, counted up from the pointer
                let angle = (180 + step * 6) * .pi / 180
                return CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)
            }
            var band = Path()
            band.addArc(center: center, radius: radius, startAngle: .degrees(130), endAngle: .degrees(230), clockwise: false)
            context.stroke(band, with: .linearGradient(Gradient(colors: [color.opacity(0.1), color, color.opacity(0.1)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)), lineWidth: 16)
            let base = value.rounded(.down), offset = value - base
            for step in -8...8 {
                let place = Double(step) - offset, number = ((Int(base) + step) % count + count) % count, fade = max(0, 1 - abs(place) / 8)
                var tick = Path()
                tick.move(to: point(place, radius - 14))
                tick.addLine(to: point(place, radius - (number % 5 == 0 ? 26 : 20)))
                context.stroke(tick, with: .color(.white.opacity(0.6 * fade)), lineWidth: 1)
                if number % (count == 24 ? 2 : 3) == 0 {
                    context.draw(Text(String(format: "%02d", number)).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.25 + 0.75 * fade)), at: point(place, radius + 20))
                }
            }
            var pointer = Path()
            pointer.move(to: CGPoint(x: center.x - radius + 10, y: center.y))
            pointer.addLine(to: CGPoint(x: center.x - radius + 18, y: center.y - 5))
            pointer.addLine(to: CGPoint(x: center.x - radius + 18, y: center.y + 5))
            context.fill(pointer, with: .color(.white))
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.2), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
    }
}

/// Scroll or drag to turn the dial. SwiftUI on macOS 14 has no scroll-wheel gesture.
struct DialInput: NSViewRepresentable {
    let turn: (Int) -> Void
    final class Input: NSView {
        var turn: (Int) -> Void = { _ in }
        private var distance = 0.0
        private func move(_ points: Double) {
            distance += points
            let steps = Int(distance / 9)
            guard steps != 0 else { return }
            distance -= Double(steps) * 9
            turn(steps)
            if Prefs.shared.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { distance = 0 }
        override func mouseDragged(with event: NSEvent) { move(event.deltaY) }
        override func scrollWheel(with event: NSEvent) {
            if abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) { return super.scrollWheel(with: event) } // a swipe between layouts
            move(event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 9)
        }
    }
    func makeNSView(context: Context) -> Input { Input() }
    func updateNSView(_ view: Input, context: Context) { view.turn = turn }
}

// MARK: Mirror

struct MirrorCard: View {
    @ObservedObject var state: AppState
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Group {
            if [.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video)) {
                EmptyState(symbol: "video.slash", title: "Camera access is off", detail: "Turn it on to check your framing before a call.", button: ("Open System Settings", { openPrivacySettings("Camera") }))
            } else if state.mirrorOn {
                CameraPreview().clipShape(shape).accessibilityLabel("Camera preview")
                    .overlay(alignment: .topTrailing) { CircleButton(label: "Stop mirror", symbol: "xmark", size: 22) { state.mirrorOn = false }.padding(8) }
            } else {
                Button { state.mirrorOn = true } label: {
                    VStack(spacing: 8) { Image(systemName: "web.camera").font(.system(size: 26, weight: .light)); Text("Start mirror").font(.system(size: 13, weight: .medium)) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(shape)
                }
                .buttonStyle(.plain)
            }
        }
        .background(.white.opacity(0.07), in: shape)
    }
}

struct CameraPreview: NSViewRepresentable {
    final class Camera: NSView {
        let session = AVCaptureSession()
        let queue = DispatchQueue(label: "camera")
        var stopped = false // read and written on queue

        func start() {
            let preview = AVCaptureVideoPreviewLayer(session: session)
            preview.videoGravity = .resizeAspectFill
            layer = preview
            wantsLayer = true
            AVCaptureDevice.requestAccess(for: .video) { [self] granted in
                guard granted else { return }
                queue.async { [self] in
                    guard !stopped, let device = AVCaptureDevice.default(for: .video),
                          let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else { return }
                    session.addInput(input)
                    if let connection = preview.connection, connection.isVideoMirroringSupported {
                        connection.automaticallyAdjustsVideoMirroring = false
                        connection.isVideoMirrored = true
                    }
                    session.startRunning()
                }
            }
        }
        func stop() { queue.async { [self] in stopped = true; session.stopRunning() } }
    }
    func makeNSView(context: Context) -> Camera { let view = Camera(); view.start(); return view }
    func updateNSView(_ view: Camera, context: Context) {}
    static func dismantleNSView(_ view: Camera, coordinator: ()) { view.stop() }
}

