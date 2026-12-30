import ServiceManagement
import SwiftUI

/// Every user preference, in one place. Changes apply immediately.
final class Prefs: ObservableObject {
    static let shared = Prefs()

    enum Opening: String, CaseIterable { case hover = "Hovering", click = "Clicking" }
    enum Display: String, CaseIterable { case notch = "Built-in display", main = "Main display" }
    enum Accent: String, CaseIterable { case artwork = "Album artwork", white = "White", system = "System accent", custom = "Custom" }
    enum Units: String, CaseIterable { case automatic = "Automatic", celsius = "Celsius", fahrenheit = "Fahrenheit" }
    enum Indicator: String, CaseIterable { case bars = "Bars", ring = "Progress ring" }
    enum Background: String, CaseIterable { case glass = "Glass", black = "Black" }
    enum PanelSize: String, CaseIterable {
        case standard = "Standard", large = "Large"
        var size: CGSize { self == .standard ? CGSize(width: 680, height: 244) : CGSize(width: 800, height: 290) }
    }
    enum Opens: String, CaseIterable {
        case smooth = "Smooth", quick = "Quick", slow = "Slow", instant = "Instant"
        var opening: Animation? { self == .smooth ? .spring(duration: 0.35, bounce: 0.15) : self == .quick ? .easeOut(duration: 0.18) : self == .slow ? .spring(duration: 0.65, bounce: 0.1) : nil }
        var closing: Double { self == .smooth ? 0.2 : self == .quick ? 0.12 : self == .slow ? 0.4 : 0 }
    }
    enum Pane: String, CaseIterable {
        case general = "General", appearance = "Appearance", animation = "Animation", tabs = "Layouts", alerts = "Alerts", music = "Music"
        case clipboard = "Clipboard", snippets = "Snippets", timer = "Timer", shortcuts = "Shortcuts", weather = "Weather", voice = "Assistant", about = "About"
        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .appearance: "paintpalette"
            case .animation: "eyes"
            case .tabs: "rectangle.split.2x1"
            case .alerts: "bell"
            case .snippets: "curlybraces"
            case .music: "music.note"
            case .clipboard: "doc.on.clipboard"
            case .timer: "timer"
            case .shortcuts: "keyboard"
            case .weather: "cloud.sun"
            case .voice: "waveform"
            case .about: "info.circle"
            }
        }
    }

    @AppStorage("opening") var opening = Opening.hover
    @AppStorage("hoverDelay") var hoverDelay = 0.15
    @AppStorage("haptics") var haptics = true
    @AppStorage("display") var display = Display.notch
    @AppStorage("startTab") var startTab = "" // empty means the last one used
    @AppStorage("menuBarIcon") var menuBarIcon = true
    @AppStorage("hud") var hud = true
    @AppStorage("accent") var accent = Accent.artwork
    @AppStorage("customAccent") var customAccent = "#FF9F0A"
    @AppStorage("background") var background = Background.glass
    @AppStorage("panelSize") var panelSize = PanelSize.standard
    @AppStorage("wings") var wings = true
    @AppStorage("indicator") var indicator = Indicator.bars
    @AppStorage("flatHeight") var flatHeight = 0.0 // on displays without a camera cutout; 0 follows the menu bar
    @AppStorage("layouts") var layoutText = ""
    @AppStorage("clipboard") var clipboard = true
    @AppStorage("pasteOnClick") var pasteOnClick = true
    @AppStorage("alerts") var alerts = true
    @AppStorage("face") var face = true
    @AppStorage("faceStyle") var faceStyle = FaceLook.Style.classic
    @AppStorage("facePace") var facePace = FaceLook.Pace.normal
    @AppStorage("faceFollow") var faceFollow = true
    @AppStorage("faceBlink") var faceBlink = true
    @AppStorage("faceTricks") var faceTricks = true
    @AppStorage("faceColor") var faceColor = "#FFFFFF"
    @AppStorage("faceImage") var faceImage = "" // a file in Application Support
    @AppStorage("opens") var opens = Opens.smooth
    @AppStorage("screenshots") var screenshots = false // these two make macOS ask for folder access
    @AppStorage("downloads") var downloads = false
    @AppStorage("calls") var calls = true
    @AppStorage("player") var player = "" // bundle identifier of the pinned player; empty shows whatever is playing
    @AppStorage("focusMinutes") var focusMinutes = 25
    @AppStorage("breakMinutes") var breakMinutes = 5
    @AppStorage("tabOrder") var tabOrder = ""
    @AppStorage("hiddenTabs") var hiddenTabs = ""
    @AppStorage("lyrics") var lyrics = true
    @AppStorage("lockScreen") var lockScreen = false
    @AppStorage("timerPresets") var timerPresets = "5, 10, 25, 45"
    @AppStorage("units") var units = Units.automatic
    @AppStorage("agents") var agents = false
    @AppStorage("autoUpdate") var autoUpdate = true
    @AppStorage("voice") var voice = false // it makes macOS ask for the microphone
    @AppStorage("voiceName") var voiceName = "Iris"
    @AppStorage("voiceWake") var voiceWake = true
    @AppStorage("voiceOnline") var voiceOnline = true
    @AppStorage("voiceVoice") var voiceVoice = "" // an identifier; empty is the best one installed
    @AppStorage("voiceMouth") var voiceMouth = Companion.Mouth.automatic
    @AppStorage("voiceBrows") var voiceBrows = true
    @AppStorage("voiceBlush") var voiceBlush = true
    @AppStorage("voiceStrength") var voiceStrength = Companion.Strength.normal
    @Published var pane = Pane.general

    /// Assigns each default, because deleting the stored values leaves the cached ones in use. Keep in step with the list above.
    func reset() {
        (opening, hoverDelay, haptics, display, startTab, menuBarIcon, hud) = (.hover, 0.15, true, .notch, "", true, true)
        (background, accent, customAccent, panelSize, wings, indicator, flatHeight, layoutText, clipboard, tabOrder, hiddenTabs) = (.glass, .artwork, "#FF9F0A", .standard, true, .bars, 0, "", true, "", "")
        (pasteOnClick, alerts, face, player, focusMinutes, breakMinutes) = (true, true, true, "", 25, 5)
        (faceStyle, facePace, faceFollow, faceBlink, faceTricks, faceColor, opens, screenshots, downloads) = (.classic, .normal, true, true, true, "#FFFFFF", .smooth, false, false)
        (calls, lyrics, lockScreen, timerPresets, units, agents, autoUpdate) = (true, true, false, "5, 10, 25, 45", .automatic, false, true)
        (voice, voiceName, voiceWake, voiceOnline, voiceVoice) = (false, "Iris", true, true, "")
        (voiceMouth, voiceBrows, voiceBlush, voiceStrength) = (.automatic, true, true, .normal)
    }

    var look: FaceLook { FaceLook(style: faceStyle, pace: facePace, follow: faceFollow, blink: faceBlink, tricks: faceTricks, color: faceColor, image: faceImage) }
    var allTabs: [Tab] { orderedTabs(tabOrder).filter { $0 != .music } } // music is reached through the layouts
    var visibleTabs: [Tab] {
        let hidden = hiddenTabs.split(separator: ",").map(String.init)
        return allTabs.filter { !hidden.contains($0.rawValue) }
    }
    var layouts: [[Tab]] {
        get { parseLayouts(layoutText) }
        set { layoutText = newValue.map { $0.map(\.rawValue).joined(separator: "+") }.joined(separator: ",") }
    }
    func moveTabs(from source: IndexSet, to target: Int) {
        var tabs = allTabs
        tabs.move(fromOffsets: source, toOffset: target)
        tabOrder = tabs.map(\.rawValue).joined(separator: ",")
    }
    func setTab(_ tab: Tab, visible: Bool) {
        let hidden = allTabs.filter { $0 == tab ? !visible : !visibleTabs.contains($0) }
        hiddenTabs = hidden.map(\.rawValue).joined(separator: ",")
    }

    func color(artwork: NSColor?) -> Color {
        switch accent {
        case .artwork: artwork.map(Color.init(nsColor:)) ?? .white
        case .white: .white
        case .system: Color(nsColor: .controlAccentColor)
        case .custom: Color(nsColor: NSColor(hex: customAccent) ?? .white)
        }
    }
    var fahrenheit: Bool { units == .automatic ? Locale.current.measurementSystem == .us : units == .fahrenheit }
}

extension NSColor {
    convenience init?(hex: String) {
        guard hex.count == 7, hex.hasPrefix("#"), let value = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
    }
    var hex: String {
        guard let c = usingColorSpace(.sRGB) else { return "#FFFFFF" }
        return String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }
    /// The same hue, light enough to read on black.
    var readableOnBlack: NSColor {
        guard let c = usingColorSpace(.sRGB) else { return .white }
        return NSColor(hue: c.hueComponent, saturation: min(c.saturationComponent, 0.65), brightness: max(c.brightnessComponent, 0.85), alpha: 1)
    }
}

struct SettingsView: View {
    let state: AppState
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var weather: Weather
    @ObservedObject var shortcuts: Shortcuts
    @ObservedObject var updates: Updates

    init(state: AppState) {
        self.state = state
        weather = state.weather
        shortcuts = state.shortcuts
        updates = state.updates
    }

    var body: some View {
        HStack(spacing: 0) {
            List(Prefs.Pane.allCases, id: \.self, selection: Binding(get: { prefs.pane }, set: { pane in if let pane { DispatchQueue.main.async { prefs.pane = pane } } })) {
                Label($0.rawValue, systemImage: $0.symbol)
            }
            .listStyle(.sidebar).frame(width: 170)
            Divider()
            Group {
                switch prefs.pane {
                case .general: general
                case .appearance: appearance
                case .animation: AnimationSettings()
                case .tabs: tabs
                case .alerts: AlertSettings(state: state, screenshots: state.screenshots)
                case .music: music
                case .clipboard: clipboard
                case .snippets: SnippetSettings(snippets: state.snippets)
                case .timer: timer
                case .shortcuts: shortcutList
                case .weather: weatherForm
                case .voice: VoiceSettings(voice: state.voice)
                case .about: about
                }
            }
            .formStyle(.grouped).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(width: 660, height: 560)
    }

    private func note(_ text: String) -> some View { Text(text).font(.caption).foregroundStyle(.secondary) }

    private func toggle(_ title: String, _ detail: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { Text(title); Text(detail) }
    }

    private var general: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: Binding(
                    get: { SMAppService.mainApp.status == .enabled },
                    set: { on in
                        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                        catch { NSAlert(error: error).runModal() }
                        prefs.objectWillChange.send() // the system owns this value, so redraw to read it back
                    }))
                toggle("Show menu bar icon", "Without it, open Settings from the gear in the notch.", $prefs.menuBarIcon)
                Picker("Show on", selection: $prefs.display) { ForEach(Prefs.Display.allCases, id: \.self) { Text($0.rawValue) } }
            }
            Section("Opening the notch") {
                Picker("Open by", selection: $prefs.opening) { ForEach(Prefs.Opening.allCases, id: \.self) { Text($0.rawValue) } }
                if prefs.opening == .hover {
                    Picker(selection: $prefs.hoverDelay) {
                        Text("None").tag(0.0)
                        Text("Short").tag(0.15)
                        Text("Long").tag(0.4)
                    } label: { Text("Delay"); Text("A delay avoids opening it on the way to the menu bar.") }
                }
                Picker("Start on", selection: $prefs.startTab) {
                    Text("Last used").tag("")
                    Text("First layout").tag("layout")
                    ForEach(prefs.visibleTabs, id: \.self) { Text($0.rawValue).tag($0.rawValue) }
                }
                Toggle("Trackpad feedback", isOn: $prefs.haptics)
            }
            Section { Button("Quit FreeGlyph") { NSApp.terminate(nil) } }
        }
    }

    private var appearance: some View {
        Form {
            Section {
                Picker(selection: $prefs.background) { ForEach(Prefs.Background.allCases, id: \.self) { Text($0.rawValue) } } label: {
                    Text("Background"); Text("Glass turns black when Reduce Transparency is on in macOS.")
                }
                .pickerStyle(.segmented)
                Picker("Accent colour", selection: $prefs.accent) { ForEach(Prefs.Accent.allCases, id: \.self) { Text($0.rawValue) } }
                if prefs.accent == .custom {
                    ColorPicker("Custom colour", selection: Binding(
                        get: { Color(nsColor: NSColor(hex: prefs.customAccent) ?? .white) },
                        set: { prefs.customAccent = NSColor($0).hex }), supportsOpacity: false)
                }
                Picker("Panel size", selection: $prefs.panelSize) { ForEach(Prefs.PanelSize.allCases, id: \.self) { Text($0.rawValue) } }
                    .pickerStyle(.segmented)
                toggle("Show activity beside the closed notch", "Artwork while music plays, and the time left on a timer.", $prefs.wings)
                if prefs.wings { Picker("While music plays, show", selection: $prefs.indicator) { ForEach(Prefs.Indicator.allCases, id: \.self) { Text($0.rawValue) } } }
                Picker("Height on displays without a notch", selection: $prefs.flatHeight) {
                    Text("Same as menu bar").tag(0.0)
                    ForEach([24.0, 28, 32, 36, 40], id: \.self) { Text("\(Int($0)) points").tag($0) }
                }
            }
            Section { Button("Show the Notch") { state.showPanel() } }
        }
    }

    private var tabs: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Layouts").font(.headline)
            note("Swipe sideways in the notch to move between these.")
            ForEach(prefs.layouts.indices, id: \.self) { index in
                HStack {
                    side(index, 0)
                    side(index, 1)
                    Button { prefs.layouts.remove(at: index) } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).disabled(prefs.layouts.count == 1).accessibilityLabel("Remove layout \(index + 1)")
                }
            }
            Button("Add Layout") { prefs.layouts.append([.music, .timer]) }.disabled(prefs.layouts.count >= 6)
            Text("Buttons").font(.headline).padding(.top, 6)
            note("Drag to reorder. Turn off the ones you don't use.")
            List {
                ForEach(prefs.allTabs, id: \.self) { tab in
                    let visible = prefs.visibleTabs.contains(tab)
                    HStack {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).accessibilityHidden(true)
                        Label(tab.rawValue, systemImage: tab.symbol)
                        Spacer()
                        Toggle(tab.rawValue, isOn: Binding(get: { visible }, set: { prefs.setTab(tab, visible: $0) }))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                    }
                    .padding(.vertical, 3)
                }
                .onMove(perform: prefs.moveTabs)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .padding(20)
    }

    /// One half of a layout. The right half can be empty, which gives the left one the whole panel.
    private func side(_ index: Int, _ slot: Int) -> some View {
        Picker(slot == 0 ? "Left" : "Right", selection: Binding<Tab?>(
            get: { prefs.layouts.indices.contains(index) ? prefs.layouts[index].dropFirst(slot).first : nil },
            set: { tab in
                guard prefs.layouts.indices.contains(index) else { return }
                var pair: [Tab?] = [prefs.layouts[index][0], prefs.layouts[index].dropFirst().first]
                pair[slot] = tab
                prefs.layouts[index] = pair.compactMap { $0 }
            })) {
            if slot == 1 { Text("Nothing").tag(Tab?.none) }
            ForEach(Tab.allCases.filter { tab in !tab.wide && prefs.layouts.indices.contains(index) && prefs.layouts[index].dropFirst(1 - slot).first != tab }, id: \.self) { Text($0.rawValue).tag(Tab?.some($0)) }
        }
        .labelsHidden().accessibilityLabel("Layout \(index + 1), \(slot == 0 ? "left" : "right")")
    }

    private var music: some View {
        Form {
            toggle("Show lyrics", "Sends the song title, artist, album and length to lrclib.net while the music view is open.", $prefs.lyrics)
            toggle("Show on the lock screen", "Anyone at your Mac can then see and control what's playing.", $prefs.lockScreen)
        }
    }

    private var clipboard: some View {
        Form {
            Section {
                toggle("Clipboard history", "Keeps the last \(Clipboard.limit) things you copy until you quit. Passwords from password managers are skipped.", $prefs.clipboard)
                toggle("Paste when clicked", "Pastes straight into the app you're using. Without this, or without Accessibility access, a click copies.", $prefs.pasteOnClick)
                if prefs.pasteOnClick, !Accessibility.allowed { Button("Allow Pasting…") { Accessibility.ask() } }
            } footer: {
                note("Pinned items are saved on this Mac until you unpin or delete them.")
            }
        }
    }

    private var timer: some View {
        Form {
            Section {
                Picker("Focus for", selection: $prefs.focusMinutes) { ForEach([15, 20, 25, 30, 45, 50, 60], id: \.self) { Text("\($0) minutes").tag($0) } }
                Picker("Break for", selection: $prefs.breakMinutes) { ForEach([3, 5, 10, 15], id: \.self) { Text("\($0) minutes").tag($0) } }
            } header: { Text("Focus sessions") } footer: {
                note("Breaks start by themselves. After \(Focus.set) sessions the break is three times as long.")
            }
            TextField("Timer presets, in minutes", text: $prefs.timerPresets, prompt: Text("5, 10, 25, 45"))
        }
    }

    private var shortcutList: some View {
        Form {
            Section {
                ForEach(Shortcuts.Action.allCases, id: \.self) { action in
                    LabeledContent(action.rawValue) {
                        Button(shortcuts.recording == action ? "Press keys" : shortcuts.combos[action.rawValue]?.label ?? "Not set") { shortcuts.record(action) }
                    }
                }
            } footer: {
                note(shortcuts.message.isEmpty ? "Click one, then press the keys. Delete clears it and Escape cancels." : shortcuts.message)
            }
        }
    }

    private var weatherForm: some View {
        Form {
            Section {
                LabeledContent("City", value: weather.city?.label ?? "Not set")
                TextField("Find a city", text: $weather.query, prompt: Text("Type a name")).textFieldStyle(.roundedBorder).autocorrectionDisabled()
                    .onSubmit { if let first = weather.results.first { weather.choose(first) } }
                ForEach(weather.results) { city in
                    LabeledContent(city.label) { Button("Choose") { weather.choose(city) }.accessibilityLabel("Choose \(city.label)") }
                }
                if !weather.message.isEmpty { note(weather.message) }
            }
            Picker("Temperature", selection: $prefs.units) { ForEach(Prefs.Units.allCases, id: \.self) { Text($0.rawValue) } }
                .onChange(of: prefs.units) { weather.reload() }
        }
        .task(id: weather.query) { await weather.search() }
    }

    private var about: some View {
        Form {
            Section {
                LabeledContent("Version", value: updates.version)
                if !updates.repo.isEmpty {
                    Toggle("Check for updates daily", isOn: $prefs.autoUpdate)
                    if let version = updates.available { Button("Download \(version)", action: updates.openDownload) }
                    else { Button("Check Now") { Task { await updates.check() } } }
                    if !updates.message.isEmpty { note(updates.message) }
                }
                Button("Show Licences") {
                    if let url = Bundle.main.url(forResource: "mediaremote-adapter-LICENSE", withExtension: "txt") { NSWorkspace.shared.open(url) }
                }
            }
            Section {
                Button("Reset Settings", role: .destructive) {
                    let alert = NSAlert()
                    alert.messageText = "Reset all settings?"
                    alert.informativeText = "Your shelf, pinned items, snippets, city, shortcuts and agent alerts stay as they are."
                    alert.addButton(withTitle: "Reset")
                    alert.addButton(withTitle: "Cancel")
                    if alert.runModal() == .alertFirstButtonReturn { state.media.pin(""); prefs.reset(); weather.reload() }
                }
            }
        }
    }

}

struct AlertSettings: View {
    let state: AppState
    @ObservedObject var screenshots: Screenshots
    @ObservedObject var prefs = Prefs.shared
    @StateObject private var redraw = Flag()
    var body: some View {
        Form {
            Section {
                toggle("Volume and brightness", "Shows the new level beside the notch when you change it.", $prefs.hud)
                if prefs.hud, !Accessibility.allowed {
                    LabeledContent { Button("Allow…") { Accessibility.ask() } } label: { Text("Hide the macOS overlay too"); Text("Needs Accessibility access, so FreeGlyph can answer those keys itself. Allow it again after each update.") }
                }
                toggle("Battery and headphones", "Shows when power is connected, the battery is low, or Bluetooth headphones connect.", $prefs.alerts)
                toggle("Calls", "Shows the app, the time and a mute button while you're on a call. FreeGlyph never listens.", $prefs.calls)
            }
            Section {
                toggle("New screenshots", "Puts each one on the shelf. macOS will ask for access to the folder they are saved in.", $prefs.screenshots)
                if screenshots.blocked { Button("Allow Folder Access…") { openPrivacySettings("FilesAndFolders") } }
                toggle("Downloads", "Shows progress beside the notch, then puts the file on the shelf. Works with files your browser saves in Downloads.", $prefs.downloads)
            }
            Section {
                agent(.claude, "Adds hooks to ~/.claude/settings.json. New sessions use them.")
                agent(.codex, "Adds hooks to ~/.codex/hooks.json. Codex asks you to approve them: type /hooks.")
            } header: { Text("When an agent finishes or needs you") } footer: {
                Text("A copy of your settings is kept beside the original. Turning this off removes only what FreeGlyph added.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .onReceive(DistributedNotificationCenter.default().publisher(for: Accessibility.changed).delay(for: 0.5, scheduler: DispatchQueue.main)) { _ in redraw.on.toggle() }
    }
    private func toggle(_ title: String, _ detail: String, _ value: Binding<Bool>) -> some View { Toggle(isOn: value) { Text(title); Text(detail) } }
    private func agent(_ client: AgentClient, _ detail: String) -> some View {
        toggle(client.rawValue, detail, Binding(get: { AgentHooks.connected(client) }, set: { on in
            do {
                try AgentHooks.set(client, on: on)
                if AgentClient.allCases.contains(where: { AgentHooks.connected($0) }) { state.agentAlerts.start() } else { state.agentAlerts.stop() }
            } catch { NSAlert(error: error).runModal() }
            redraw.on.toggle() // the file owns this value, so redraw to read it back
        }))
    }
}

struct SnippetSettings: View {
    @ObservedObject var snippets: Snippets
    @StateObject private var chosen = Chosen()
    final class Chosen: ObservableObject { @Published var id: UUID? }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !snippets.list.isEmpty { list }
            HStack {
                Button("New Snippet") { let new = Snippet(); snippets.list.insert(new, at: 0); chosen.id = new.id }
                Button("Delete") { snippets.list.removeAll { $0.id == chosen.id }; chosen.id = nil }.disabled(chosen.id == nil)
            }
            if let index = snippets.list.firstIndex(where: { $0.id == chosen.id }) {
                TextField("Name", text: field(index, \.name))
                TextEditor(text: field(index, \.text)).font(.system(size: 12, design: .monospaced)).autocorrectionDisabled()
                    .scrollContentBackground(.hidden).padding(6).background(.quaternary, in: RoundedRectangle(cornerRadius: 8)).accessibilityLabel("Text")
            } else {
                Text(snippets.list.isEmpty ? "Save commands, code or replies here, then find them in the clipboard view." : "Choose a snippet to edit it.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text("Saved unencrypted on this Mac, so don't keep passwords here.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(20)
    }
    private var list: some View {
        List(selection: $chosen.id) {
            ForEach(snippets.list) { snippet in Text(snippet.title.isEmpty ? "New snippet" : snippet.title).lineLimit(1).tag(snippet.id) }
                .onMove { snippets.list.move(fromOffsets: $0, toOffset: $1) }
        }
        .frame(height: 170).clipShape(RoundedRectangle(cornerRadius: 10))
    }
    /// Checks the index, because a field can still write once after its snippet is deleted.
    private func field(_ index: Int, _ path: WritableKeyPath<Snippet, String>) -> Binding<String> {
        Binding(get: { snippets.list.indices.contains(index) ? snippets.list[index][keyPath: path] : "" }, set: { if snippets.list.indices.contains(index) { snippets.list[index][keyPath: path] = $0 } })
    }
}
