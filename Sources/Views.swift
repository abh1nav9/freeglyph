import SwiftUI

// Design rule: the panel grows out of the black notch and turns to glass below it. Colour comes from content
// (album art, calendars, weather), names an activity, or marks something that needs attention. Never decoration.

enum Theme {
    static let dim = Color.white.opacity(0.68) // secondary text; keeps 4.5:1 over glass on a white window
    // Checked for colour-blind separation on the dark panel, in this order.
    static let blue = Color(red: 0.20, green: 0.55, blue: 0.93), orange = Color(red: 0.91, green: 0.40, blue: 0.14), aqua = Color(red: 0, green: 0.66, blue: 0.53)
    static let violet = Color(red: 0.60, green: 0.53, blue: 0.94), yellow = Color(red: 0.98, green: 0.70, blue: 0.08), green = Color(red: 0.04, green: 0.67, blue: 0.14)
}

enum Tab: String, CaseIterable {
    case music = "Music", agenda = "Calendar", shelf = "Shelf", mirror = "Mirror", timer = "Timer"
    case weather = "Weather", stats = "System", clipboard = "Clipboard", servers = "Servers", agents = "Agents", call = "Call", voice = "Assistant"
    static let allCases: [Tab] = [.music, .agenda, .shelf, .mirror, .timer, .weather, .stats, .clipboard, .servers, .agents] // a call only shows up during one, and the assistant once it is on
    var symbol: String {
        switch self {
        case .music: "music.note"
        case .agenda: "calendar"
        case .shelf: "tray.fill"
        case .mirror: "web.camera"
        case .timer: "timer"
        case .weather: "cloud.sun.fill"
        case .stats: "waveform.path.ecg"
        case .clipboard: "doc.on.clipboard"
        case .servers: "server.rack"
        case .agents: "terminal"
        case .call: "phone.fill"
        case .voice: "waveform"
        }
    }
    var color: Color {
        switch self {
        case .timer, .voice: Theme.violet
        case .weather: Theme.yellow
        case .stats, .servers: Theme.aqua
        case .shelf, .agents: Theme.blue
        case .call: Theme.green
        default: .white
        }
    }
    /// Takes the whole panel. The others are half-width cards that can be paired.
    var wide: Bool { [.shelf, .stats, .clipboard, .servers, .agents, .call, .voice].contains(self) }
}

final class AppState: ObservableObject {
    @Published var open = false
    @Published private(set) var slots: [Tab] = [.music, .agenda] // one or two activities on screen
    @Published private(set) var page: Int? = 0 // which saved layout, or nil when an activity was opened directly
    @Published var notch = CGSize(width: 200, height: 32)
    @Published var dropping = false
    @Published var mirrorOn = false
    @Published var hud: Hud?
    @Published var typing = false // opened from the keyboard, ready to search the clipboard
    @Published var query = ""
    @Published var battery = Battery.read()
    let media = Media(), agenda = Agenda(), shelf = Shelf(), countdown = Countdown(), focus = Focus(), weather = Weather(), resources = Resources()
    let agents = Agents(), clipboard = Clipboard(), shortcuts = Shortcuts(), updates = Updates()
    let snippets = Snippets(), servers = Servers(), screenshots = Screenshots(), downloads = Downloads(), agentAlerts = AgentAlerts(), calls = Calls(), voice = Voice()
    var showSettings: (Prefs.Pane?) -> Void = { _ in }
    var showPanel: () -> Void = {}
    var paste: () -> Void = {}
    var dismiss: () -> Void = {}
    var grabText: () -> Void = {}

    func show(_ tab: Tab) {
        page = nil
        slots = tab.wide || tab == .music ? [tab] : [.music, tab]
    }
    func showPage(_ index: Int) {
        let layouts = Prefs.shared.layouts
        page = (index % layouts.count + layouts.count) % layouts.count
        slots = layouts[page!]
    }

    var openSize: CGSize { // wide enough for the header buttons on both sides of the camera
        CGSize(width: max(Prefs.shared.panelSize.size.width, notch.width + 480), height: Prefs.shared.panelSize.size.height)
    }
    /// The clock to show beside the closed notch.
    var clock: Countdown { !countdown.timerActive && focus.clock.timerActive ? focus.clock : countdown }
    var busy: Bool { calls.call != nil || media.playing || clock.active || !downloads.items.isEmpty }
    var wing: CGFloat {
        if let hud { return hud.label == nil ? 110 : 156 }
        if Prefs.shared.wings && busy { return 44 }
        return Prefs.shared.face ? 30 : 0
    }
    var closedSize: CGSize { CGSize(width: notch.width + wing * 2, height: notch.height) }
}

/// Stands in for @State, which needs full Xcode to compile with recent SDKs.
final class Flag: ObservableObject { @Published var on = false }

// MARK: Shared pieces

struct PillStyle: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .medium)).lineLimit(1)
            .padding(.horizontal, 12).frame(height: 26)
            .foregroundStyle(primary ? .black : .white)
            .background(.white.opacity((primary ? 1 : 0.14) * (configuration.isPressed ? 0.7 : 1)), in: Capsule())
            .opacity(enabled ? 1 : 0.4)
    }
}

struct IconButton: View {
    let label: String, symbol: String
    var size: CGFloat = 13
    var inset: CGFloat = 14
    let action: () -> Void
    @StateObject private var hover = Flag()
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size)).frame(width: size + inset, height: size + inset)
                .background(.white.opacity(hover.on ? 0.14 : 0), in: Capsule()).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover.on = $0 }.help(label).accessibilityLabel(label)
    }
}

/// An empty screen says what belongs there, and offers the next step when there is one.
struct EmptyState: View {
    let symbol: String, title: String, detail: String
    var button: (label: String, action: () -> Void)?
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 24, weight: .light)).foregroundStyle(Theme.dim).accessibilityHidden(true)
            Text(title).font(.system(size: 14, weight: .semibold))
            Text(detail).font(.system(size: 12)).foregroundStyle(Theme.dim).multilineTextAlignment(.center)
            if let button { Button(button.label, action: button.action).buttonStyle(PillStyle(primary: true)).padding(.top, 6) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Artwork: View {
    let image: NSImage?, size: CGFloat
    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().scaledToFill() }
            else { Image(systemName: "music.note").font(.system(size: size * 0.4)).frame(width: size, height: size).background(.white.opacity(0.1)) }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.12))
        .accessibilityHidden(true)
    }
}

/// Playing indicator. Core Animation runs it outside the app; SF Symbol effects here used up to a full CPU core.
struct PlayingBars: NSViewRepresentable {
    let color: Color
    final class Bars: NSView {
        let bars = (0..<4).map { _ in CALayer() }
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            for (i, bar) in bars.enumerated() {
                bar.frame = CGRect(x: Double(i) * 5, y: 0, width: 3, height: 14)
                bar.cornerRadius = 1.5
                bar.transform = CATransform3DMakeScale(1, [0.45, 0.9, 0.6, 0.75][i], 1)
                layer?.addSublayer(bar)
            }
        }
        required init?(coder: NSCoder) { fatalError() }
        override func viewDidMoveToWindow() { // animations are dropped whenever the layer leaves a window
            guard window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
            for (i, bar) in bars.enumerated() {
                let move = CABasicAnimation(keyPath: "transform.scale.y")
                (move.fromValue, move.toValue) = (0.25, 1.0)
                move.duration = [0.42, 0.55, 0.36, 0.48][i]
                move.autoreverses = true
                move.repeatCount = .infinity
                move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                bar.add(move, forKey: "bounce")
            }
        }
    }
    func makeNSView(context: Context) -> Bars { Bars(frame: .zero) }
    func updateNSView(_ view: Bars, context: Context) { view.bars.forEach { $0.backgroundColor = NSColor(color).cgColor } }
}

/// Progress around a pause sign, as an alternative to the bars.
struct PlayingRing: View {
    @ObservedObject var media: Media
    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            ZStack {
                Circle().stroke(.white.opacity(0.25), lineWidth: 2)
                Circle().trim(from: 0, to: media.duration > 0 ? media.position / media.duration : 0).stroke(.tint, style: StrokeStyle(lineWidth: 2, lineCap: .round)).rotationEffect(.degrees(-90))
                Image(systemName: "pause.fill").font(.system(size: 7))
            }
        }
        .frame(width: 18, height: 18)
    }
}

/// Drawn by hand because macOS greys out progress bars in a panel that never becomes the active window.
struct LevelBar: View {
    let value: Double
    var body: some View {
        GeometryReader { area in
            Capsule().fill(.white.opacity(0.18)).overlay(alignment: .leading) { Capsule().fill(.tint).frame(width: area.size.width * min(1, max(0, value))) }
        }
        .frame(height: 5)
    }
}

struct HudView: View {
    let hud: Hud
    var gap: CGFloat = 0
    var body: some View {
        let color: Color = hud.warning ? .orange : .white, side: CGFloat = hud.label == nil ? 90 : 136
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: hud.symbol).font(.system(size: 13))
                if let label = hud.label { Text(label).font(.system(size: 12, weight: .medium)).lineLimit(1) }
            }
            .foregroundStyle(color).frame(width: side, alignment: .leading)
            Color.clear.frame(width: gap, height: 1)
            HStack(spacing: 7) {
                if let level = hud.level {
                    Capsule().fill(.white.opacity(0.25)).frame(width: 44, height: 5)
                        .overlay(alignment: .leading) { Capsule().fill(color).frame(width: 44 * min(1, max(0, level))) }
                }
                Text(value).font(.system(size: 12, weight: .medium)).monospacedDigit().lineLimit(1).truncationMode(.middle)
            }
            .frame(width: side, alignment: .trailing)
        }
        .accessibilityElement().accessibilityLabel(hud.label ?? "Level").accessibilityValue(value)
    }
}

extension HudView { private var value: String { hud.detail ?? hud.level?.formatted(.percent.precision(.fractionLength(0))) ?? "" } }

// MARK: The notch

/// Black where it meets the notch, glass below. The dark layer keeps white text readable over a bright window.
struct GlassBackground<S: Shape>: View {
    let shape: S, header: Double
    var body: some View {
        ZStack {
            if #available(macOS 26, *) { Color.clear.glassEffect(.regular, in: shape) } else { Blur().clipShape(shape) }
            shape.fill(LinearGradient(stops: [
                .init(color: .black, location: 0), .init(color: .black, location: header), .init(color: .black.opacity(0.5), location: min(1, header + 0.4)),
                .init(color: .black.opacity(0.45), location: 1),
            ], startPoint: .top, endPoint: .bottom))
        }
    }
    struct Blur: NSViewRepresentable {
        func makeNSView(context: Context) -> NSVisualEffectView {
            let view = NSVisualEffectView()
            (view.material, view.blendingMode, view.state) = (.hudWindow, .behindWindow, .active)
            return view
        }
        func updateNSView(_ view: NSVisualEffectView, context: Context) {}
    }
}

struct RootView: View {
    @ObservedObject var state: AppState
    @ObservedObject var media: Media
    @ObservedObject var countdown: Countdown
    @ObservedObject var focus: Focus
    @ObservedObject var downloads: Downloads
    @ObservedObject var calls: Calls
    @ObservedObject var prefs = Prefs.shared

    init(state: AppState) {
        downloads = state.downloads
        calls = state.calls
        self.state = state
        media = state.media
        countdown = state.countdown
        focus = state.focus
    }

    var body: some View {
        let size = state.open ? state.openSize : state.closedSize
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: state.open ? 26 : 10, bottomTrailingRadius: state.open ? 26 : 10, style: .continuous)
        let glass = state.open && prefs.background == .glass && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        ZStack(alignment: .top) {
            Group {
                if glass { GlassBackground(shape: shape, header: max(state.notch.height, 32) / size.height) } else { shape.fill(.black) }
            }
            .contentShape(shape)
            .onTapGesture { state.showPanel() }
            .contextMenu {
                Button("Settings…") { state.showSettings(nil) }
                Button("Quit FreeGlyph") { NSApp.terminate(nil) }
            }
            .accessibilityElement().accessibilityLabel("Open FreeGlyph").accessibilityAddTraits(.isButton)
            .accessibilityAction { state.showPanel() }.accessibilityHidden(state.open)
            if state.open {
                OpenView(state: state, calls: calls).transition(.opacity)
                    .overlay(alignment: .bottom) {
                        if let hud = state.hud { HudView(hud: hud).padding(10).background(.black, in: Capsule()).padding(.bottom, 4) }
                    }
            } else if let hud = state.hud {
                HudView(hud: hud, gap: state.notch.width).frame(height: state.notch.height).allowsHitTesting(false)
            } else if prefs.wings && state.busy { wings.allowsHitTesting(false) }
            else if prefs.face { IdleFace(wing: state.wing, look: prefs.look).allowsHitTesting(false).accessibilityHidden(true) }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .tint(prefs.color(artwork: media.tint))
        .environment(\.colorScheme, .dark)
        .onDrop(of: [.fileURL, .url, .plainText], isTargeted: $state.dropping) { state.shelf.add($0) }
    }

    private var wings: some View {
        let countdown = state.clock, color = countdown === focus.clock ? focus.color : countdown.timerActive ? Theme.violet : Theme.aqua
        return HStack {
            if let call = calls.call { AppIcon(app: call.app, size: state.notch.height - 12) }
            else if media.playing { Artwork(image: media.art, size: state.notch.height - 10) }
            else { Image(systemName: !countdown.active ? "arrow.down" : countdown.timerActive ? "timer" : "stopwatch").font(.system(size: 13, weight: .medium)) }
            Spacer()
            if let call = calls.call {
                Group { if calls.muted { Image(systemName: "mic.slash.fill").font(.system(size: 13)).accessibilityLabel("Microphone off") } else { Text(call.started, style: .timer).font(.system(size: 11, weight: .semibold)).monospacedDigit().multilineTextAlignment(.trailing) } }
                    .foregroundStyle(calls.muted ? .orange : .green).frame(width: 38, alignment: .trailing).lineLimit(1).minimumScaleFactor(0.6)
            } else if countdown.active {
                Group {
                    if let end = countdown.end { Text(timerInterval: Date()...max(Date(), end), countsDown: true) }
                    else if let paused = countdown.pausedAt { Text(clock(paused.rounded(.up))).opacity(0.6) }
                    else if let start = countdown.watchStart { Text(start.addingTimeInterval(-countdown.watchBefore), style: .timer) }
                }
                .font(.system(size: 11, weight: .semibold)).monospacedDigit().multilineTextAlignment(.trailing)
                .foregroundStyle(color)
                .frame(width: 38, alignment: .trailing).lineLimit(1).minimumScaleFactor(0.6)
            } else if !downloads.items.isEmpty { ProgressRing(value: downloads.fraction).frame(width: 18, height: 18)
            } else if prefs.indicator == .ring { PlayingRing(media: media) }
            else { PlayingBars(color: prefs.color(artwork: media.tint)).frame(width: 18, height: 14) }
        }
        .padding(.horizontal, 10)
        .frame(height: state.notch.height)
    }
}

struct OpenView: View {
    @ObservedObject var state: AppState
    @ObservedObject var calls: Calls
    @ObservedObject var prefs = Prefs.shared
    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: max(state.notch.height, 32))
            HStack(spacing: 22) { ForEach(state.slots, id: \.self) { card($0).frame(maxWidth: .infinity, maxHeight: .infinity) } }
                .frame(maxHeight: .infinity)
                .padding(.top, 10).padding(.bottom, 18)
                .id(state.slots).transition(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .opacity : AnyTransition(.blurReplace))
        }
        .padding(.horizontal, 20)
        .overlay(alignment: .bottom) { dots.padding(.bottom, 7) }
        .animation(.easeOut(duration: 0.2), value: state.slots)
    }

    @ViewBuilder private func card(_ tab: Tab) -> some View {
        switch tab {
        case .music where state.slots.count == 1: LyricsView(media: state.media) { state.showPage(state.page ?? 0) }
        case .music: MusicCard(media: state.media) { state.show(.music) }
        case .agenda: AgendaCard(agenda: state.agenda)
        case .weather: WeatherCard(weather: state.weather) { state.showSettings(.weather) }
        case .timer: TimerCard(countdown: state.countdown, focus: state.focus)
        case .mirror: MirrorCard(state: state)
        case .shelf: ShelfView(shelf: state.shelf, downloads: state.downloads, dropping: state.dropping)
        case .stats: ResourcesView(resources: state.resources)
        case .clipboard: ClipboardView(state: state, clipboard: state.clipboard, snippets: state.snippets)
        case .servers: ServersView(servers: state.servers)
        case .agents: AgentsView(agents: state.agents, alerts: state.agentAlerts) { state.showSettings(.alerts) }
        case .call: CallView(calls: calls)
        case .voice: VoiceView(voice: state.voice) { state.showSettings(.voice) }
        }
    }

    private var header: some View {
        let tabs = prefs.visibleTabs, right: Set<Tab> = [.clipboard, .servers, .agents]
        return HStack(spacing: 4) { // the gap keeps buttons out from under the camera
            HeaderButton(label: "Layouts", symbol: "rectangle.split.2x1.fill", color: .white, selected: state.page != nil) {
                state.showPage(state.page.map { $0 + 1 } ?? 0)
            }
            ForEach(tabs.filter { !right.contains($0) }, id: \.self, content: button)
            Spacer(minLength: state.notch.width)
            if calls.call != nil { button(.call) }
            if prefs.voice { button(.voice) }
            ForEach(tabs.filter(right.contains), id: \.self, content: button)
            HeaderButton(label: "Settings", symbol: "gearshape.fill", color: .white, selected: false) { state.showSettings(nil) }
            if let battery = state.battery { BatteryRing(battery: battery) }
        }
    }
    private func button(_ tab: Tab) -> some View {
        let selected = state.page == nil && state.slots.contains(tab)
        return HeaderButton(label: tab.rawValue, symbol: tab.symbol, title: tab == .agents && calls.call == nil && !prefs.voice ? "Agents" : nil, color: tab.color, selected: selected) {
            if selected { state.showPage(0) } else { state.show(tab) }
        }
    }

    @ViewBuilder private var dots: some View {
        if let page = state.page, prefs.layouts.count > 1 {
            HStack(spacing: 5) { ForEach(prefs.layouts.indices, id: \.self) { Circle().fill(.white.opacity($0 == page ? 0.9 : 0.3)).frame(width: 4, height: 4) } }
                .accessibilityHidden(true)
        }
    }
}

struct ProgressRing: View {
    let value: Double
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.25), lineWidth: 2.5)
            Circle().trim(from: 0, to: max(0.03, value)).stroke(Theme.blue, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .animation(.linear(duration: 0.4), value: value)
        .accessibilityElement().accessibilityLabel("Download").accessibilityValue(value.formatted(.percent.precision(.fractionLength(0))))
    }
}

struct HeaderButton: View {
    let label: String, symbol: String
    var title: String?
    let color: Color, selected: Bool, action: () -> Void
    @StateObject private var hover = Flag()
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                if let title { Text(title).font(.system(size: 12, weight: .medium)).fixedSize() }
            }
            .padding(.horizontal, title == nil ? 0 : 9).frame(minWidth: 25).frame(height: 25)
            .foregroundStyle(selected ? color : .white.opacity(hover.on ? 1 : 0.8))
            .background(selected ? color.opacity(0.28) : .white.opacity(hover.on ? 0.2 : 0.1), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).onHover { hover.on = $0 }.help(label).accessibilityLabel(label).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct BatteryRing: View {
    let battery: Battery
    var body: some View {
        let low = battery.level < 0.2 && !battery.charging
        ZStack {
            Circle().stroke(.white.opacity(0.2), lineWidth: 2.5)
            Circle().trim(from: 0, to: battery.level).stroke(low ? .orange : battery.charging ? .green : .white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
            Text("\(Int((battery.level * 100).rounded()))").font(.system(size: 9, weight: .semibold)).monospacedDigit()
        }
        .frame(width: 23, height: 23).padding(.leading, 2)
        .help(battery.charging ? "Plugged in" : "On battery")
        .accessibilityElement().accessibilityLabel(battery.charging ? "Battery, plugged in" : "Battery").accessibilityValue(Text(battery.level, format: .percent.precision(.fractionLength(0))))
    }
}
