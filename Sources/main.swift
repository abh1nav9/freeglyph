import Combine
import IOKit.ps
import SwiftUI

final class NotchPanel: NSPanel {
    // AppKit would otherwise push the window below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    /// Only the clipboard search needs the keyboard. Anywhere else, a click must not take it from the app in use.
    var wantsKeyboard: () -> Bool = { false }
    override var canBecomeKey: Bool { wantsKeyboard() }
}

final class NotchHostingView: FirstClickHostingView<RootView> {
    enum Swipe { case up, down, next, previous }
    var onHover: () -> Void = {}
    var onSwipe: (Swipe) -> Void = { _ in }
    private var travel = CGSize.zero, swiped = false

    /// Two-finger swipes. Lists and the timer dial take the scrolling they need before it gets here.
    override func scrollWheel(with event: NSEvent) {
        super.scrollWheel(with: event)
        guard event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty else { return }
        if event.phase.contains(.began) { (travel, swiped) = (.zero, false) }
        let fingers: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1 // follow the fingers, whichever scroll direction is set
        travel.width += event.scrollingDeltaX * fingers
        travel.height += event.scrollingDeltaY * fingers
        guard !swiped else { return }
        if abs(travel.width) > 45, abs(travel.width) > 2 * abs(travel.height) { swiped = true; onSwipe(travel.width < 0 ? .next : .previous) }
        else if abs(travel.height) > 35, abs(travel.height) > 2 * abs(travel.width) { swiped = true; onSwipe(travel.height > 0 ? .down : .up) }
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self && $0.userInfo?["hover"] != nil }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: ["hover": true]))
    }
    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if event.trackingArea?.userInfo?["hover"] != nil { onHover() }
    }
    // Entering can be missed when the notch resizes under the pointer, so any movement inside counts too.
    override func mouseMoved(with event: NSEvent) { super.mouseMoved(with: event); onHover() }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = AppState()
    let panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private var statusItem: NSStatusItem?
    private var settings: NSWindow?
    private var closer: Timer?
    private var watchers: [AnyCancellable] = [], settingsClosed: AnyCancellable?
    private let mediaKeys = MediaKeys(), levels = Levels(), headphones = Headphones()
    private lazy var lockScreen = LockScreen(media: state.media)
    private var hudTimer: Timer?, menuOpen = false, hoverPending = false, closing = false, lastBattery: Battery?
    private var updateItem: NSMenuItem?
    @Published private var locked = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // One above the menu bar's own window, which can otherwise end up in front after a Space switch and block hovering.
        panel.level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.canHide = false // or "Hide Others" in another app would take the notch away
        panel.animationBehavior = .none
        panel.becomesKeyOnlyIfNeeded = true
        panel.wantsKeyboard = { [weak self] in self.map { $0.state.open && $0.state.slots == [.clipboard] } ?? false }
        let view = NotchHostingView(rootView: RootView(state: state))
        view.sizingOptions = []
        view.safeAreaRegions = []
        view.onHover = { [weak self] in self?.hovered() }
        view.onSwipe = { [weak self] swipe in
            guard let self else { return }
            switch swipe {
            case .down: open()
            case .up: if state.open { close() }
            case .next, .previous: if state.open { state.showPage((state.page ?? 0) + (swipe == .next ? 1 : -1)) }
            }
        }
        panel.contentView = view
        layout()
        panel.orderFrontRegardless()

        state.showSettings = { [weak self] pane in if let pane { Prefs.shared.pane = pane }; self?.showSettings() }
        state.showPanel = { [weak self] in self?.open(self?.state.hud?.tab, hold: true) }
        state.dismiss = { [weak self] in self?.close() }
        state.paste = { [weak self] in
            self?.close()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { Paste.press() } // once the other app has the keyboard back
        }
        state.countdown.onFinish = { [weak self] in self?.state.countdown.mode = .timer; self?.open(.timer) }
        state.focus.onFinish = { [weak self] in self?.state.countdown.mode = .focus; self?.open(.timer) }
        state.$dropping.removeDuplicates().filter { $0 }.sink { [weak self] _ in self?.open(.shelf) }.store(in: &watchers)
        // Published values arrive before they are stored, hence the hop to the next main-queue turn.
        state.calls.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.layout() }.store(in: &watchers)
        state.downloads.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.layout() }.store(in: &watchers)
        Publishers.Merge5(state.media.$playing.map { _ in () }, state.countdown.objectWillChange, state.focus.objectWillChange, state.$hud.map { _ in () }, Prefs.shared.objectWillChange)
            .receive(on: DispatchQueue.main).sink { [weak self] in self?.layout() }.store(in: &watchers)
        NotificationCenter.default.addObserver(self, selector: #selector(layout), name: NSApplication.didChangeScreenParametersNotification, object: nil)

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "FreeGlyph")
        let menu = NSMenu()
        let update = menu.addItem(withTitle: "Download Update…", action: #selector(downloadUpdate), keyEquivalent: "")
        update.target = self
        update.isHidden = true
        updateItem = update
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Quit FreeGlyph", action: #selector(NSApplication.terminate), keyEquivalent: "")
        item.menu = menu
        statusItem = item
        state.media.start()
        startSystemFeatures()
        // The app has no window or Dock icon, so the first launch shows where it lives.
        if !UserDefaults.standard.bool(forKey: "welcomed") {
            UserDefaults.standard.set(true, forKey: "welcomed")
            open(hold: true)
        }
    }

    private func startSystemFeatures() {
        mediaKeys.show = { [weak self] in self?.show($0) }
        levels.show = { [weak self] in self?.show($0) }
        DistributedNotificationCenter.default().publisher(for: Accessibility.changed).delay(for: 0.5, scheduler: DispatchQueue.main) // sent just before it takes effect
            .sink { [weak self] _ in self?.mediaKeys.update() }.store(in: &watchers)
        let center = NotificationCenter.default
        Prefs.shared.objectWillChange.prepend(()).receive(on: DispatchQueue.main).sink { [weak self] in
            self?.mediaKeys.enabled = Prefs.shared.hud
            self?.levels.enabled = Prefs.shared.hud
            self?.statusItem?.isVisible = Prefs.shared.menuBarIcon
            self?.state.clipboard.enabled = Prefs.shared.clipboard
            self?.state.screenshots.enabled = Prefs.shared.screenshots
            self?.state.downloads.enabled = Prefs.shared.downloads
            self?.state.calls.enabled = Prefs.shared.calls
            self?.state.voice.refresh()
        }.store(in: &watchers)
        // The notch must stay open while one of its context menus is up.
        center.publisher(for: NSMenu.didBeginTrackingNotification).sink { [weak self] _ in self?.menuOpen = true }.store(in: &watchers)
        center.publisher(for: NSMenu.didEndTrackingNotification).sink { [weak self] _ in self?.menuOpen = false }.store(in: &watchers)

        state.shortcuts.perform = { [weak self] action in
            guard let self else { return }
            switch action {
            case .toggle: if state.open { close() } else { open(hold: true) }
            case .play: state.media.togglePlay()
            case .next: state.media.next()
            case .previous: state.media.previous()
            case .clipboard:
                if state.open, state.slots == [.clipboard] { return close() }
                open(.clipboard, hold: true)
                state.typing = true
                panel.makeKey()
            case .text: grabText()
            case .mute:
                guard let call = state.calls.call else { return show(Hud(symbol: "mic.slash.fill", level: nil, label: "No call right now")) }
                state.calls.toggleMute()
                show(Hud(symbol: state.calls.muted ? "mic.slash.fill" : "mic.fill", level: nil, label: state.calls.muted ? "Microphone off" : "Microphone on", warning: state.calls.muted, detail: call.name, tab: .call))
            case .talk:
                guard Prefs.shared.voice else { return state.showSettings(.voice) }
                if state.voice.active { return close() }
                state.voice.talk()
                open(.voice, hold: !state.voice.active)
            }
        }
        state.shortcuts.register()
        state.voice.onWake = { [weak self] in self?.open(.voice) }
        state.calls.$call.map { $0 != nil }.combineLatest($locked).receive(on: DispatchQueue.main).sink { [weak self] in self?.state.voice.paused = $0 || $1 }.store(in: &watchers)

        let system = DistributedNotificationCenter.default()
        system.publisher(for: Notification.Name("com.apple.screenIsLocked")).receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.mediaKeys.paused = true
            self?.locked = true
            if Prefs.shared.lockScreen { self?.lockScreen.show() }
        }.store(in: &watchers)
        system.publisher(for: Notification.Name("com.apple.screenIsUnlocked")).receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.mediaKeys.paused = false
            self?.locked = false
            self?.lockScreen.hide()
        }.store(in: &watchers)

        let powerChanged: IOPowerSourceCallbackType = { Unmanaged<AppDelegate>.fromOpaque($0!).takeUnretainedValue().powerChanged() }
        if let source = IOPSNotificationCreateRunLoopSource(powerChanged, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        self.powerChanged()
        headphones.onConnect = { [weak self] in if Prefs.shared.alerts { self?.show($0, for: 3) } }
        headphones.start()
        state.grabText = { [weak self] in self?.grabText() }
        state.calls.onStart = { [weak self] call in
            if self?.state.open == false { self?.state.show(.call) } // what the next hover opens
            self?.show(Hud(symbol: "phone.fill", level: nil, label: "On a call", detail: call.name, tab: .call), for: 3)
        }
        state.calls.onEnd = { [weak self] in if self?.state.slots == [.call] { self?.state.showPage(0) } }
        state.screenshots.onNew = { [weak self] url in
            self?.state.shelf.addAutomatically(url)
            self?.show(Hud(symbol: "camera.viewfinder", level: nil, label: "Screenshot", detail: "On the shelf", tab: .shelf), for: 3)
        }
        state.downloads.onDone = { [weak self] url in
            self?.state.shelf.addAutomatically(url)
            self?.show(Hud(symbol: "arrow.down.circle.fill", level: nil, label: "Downloaded", detail: url.lastPathComponent, tab: .shelf), for: 4)
        }
        state.agentAlerts.onAlert = { [weak self] alert in
            // No need to announce the end of something you're watching.
            if !alert.waiting, let app = alert.app, app == NSWorkspace.shared.frontmostApplication?.bundleIdentifier { return }
            self?.show(Hud(symbol: alert.waiting ? "exclamationmark.bubble.fill" : "checkmark.circle.fill", level: nil, label: alert.title, warning: alert.waiting, detail: alert.project, tab: .agents), for: alert.waiting ? 8 : 4)
        }
        if AgentClient.allCases.contains(where: { AgentHooks.connected($0) }) { state.agentAlerts.start() }

        state.updates.$available.receive(on: DispatchQueue.main).sink { [weak self] in self?.updateItem?.isHidden = $0 == nil }.store(in: &watchers)
        Timer.publish(every: 86400, on: .main, in: .common).autoconnect().map { _ in () }.prepend(()).sink { [weak self] in
            guard Prefs.shared.autoUpdate else { return }
            Task { await self?.state.updates.check() }
        }.store(in: &watchers)
    }

    private var grabbing = false
    private func grabText() {
        guard !grabbing else { return }
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            return show(Hud(symbol: "text.viewfinder", level: nil, label: "Copy text", warning: true, detail: "Needs permission"), for: 4)
        }
        grabbing = true
        if state.open { close() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in // so the notch isn't in the picture
            ScreenText.grab(reading: { self?.show(Hud(symbol: "text.viewfinder", level: nil, label: "Reading text"), for: 90) }) { result in
                self?.grabbing = false
                guard let self, let result else { return }
                if result.text.isEmpty { return self.show(Hud(symbol: "text.viewfinder", level: nil, label: "Copy text", detail: "No text found"), for: 2.5) }
                self.state.clipboard.copy(text: result.text)
                let start = result.text.split(separator: "\n").first.map(String.init)
                self.show(Hud(symbol: "text.viewfinder", level: nil, label: "Text copied", detail: result.quick ? "Quick read, check it" : start, tab: .clipboard), for: result.quick ? 4 : 2.5)
            }
        }
    }

    @objc private func downloadUpdate() { state.updates.openDownload() }

    private func powerChanged() {
        state.battery = Battery.read()
        guard let battery = state.battery else { return }
        defer { lastBattery = battery }
        guard Prefs.shared.alerts else { return }
        if !battery.charging, batteryWarning(from: lastBattery?.level, to: battery.level) {
            show(Hud(symbol: "battery.25percent", level: battery.level, label: "Low battery", warning: true), for: 4)
        } else if let lastBattery, lastBattery.charging != battery.charging {
            show(Hud(symbol: battery.charging ? "bolt.fill" : "battery.75percent", level: battery.level, label: battery.charging ? "Charging" : "Battery"))
        }
    }

    func show(_ hud: Hud, for seconds: Double = 1.5) {
        state.hud = hud
        hudTimer?.invalidate()
        hudTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.state.hud = nil }
    }

    func applicationWillTerminate(_ notification: Notification) { state.media.stop(); state.clipboard.clear(); state.agentAlerts.stop(); state.calls.stop(); state.voice.paused = true }

    @objc func layout() {
        let builtIn = Prefs.shared.display == .notch ? NSScreen.screens.first { $0.safeAreaInsets.top > 0 } : nil
        guard let screen = builtIn ?? NSScreen.screens.first else { return }
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            state.notch = CGSize(width: screen.frame.width - left.width - right.width, height: screen.safeAreaInsets.top)
        } else {
            state.notch = CGSize(width: 180, height: Prefs.shared.flatHeight > 0 ? Prefs.shared.flatHeight : max(24, screen.frame.maxY - screen.visibleFrame.maxY))
        }
        let size = state.open ? state.openSize : state.closedSize
        panel.setFrame(NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height), display: true)
        if !state.open, pointerInside, !closing { hovered() }
    }

    /// Unlike `contains`, this counts a pointer pushed against the top edge of the screen.
    private var pointerInside: Bool { NSMouseInRect(NSEvent.mouseLocation, panel.frame, false) }

    private func hovered() {
        guard Prefs.shared.opening == .hover, !state.open, !hoverPending else { return }
        hoverPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Prefs.shared.hoverDelay) { [weak self] in
            guard let self else { return }
            hoverPending = false
            if pointerInside { open(state.hud?.tab) }
        }
    }

    /// `hold` keeps it open until the pointer has been inside once, for opening from the keyboard.
    func open(_ tab: Tab? = nil, hold: Bool = false) {
        var hold = hold
        guard !state.open else { if let tab { state.show(tab) }; return }
        let prefs = Prefs.shared
        if let tab = tab ?? Tab(rawValue: prefs.startTab) { state.show(tab) }
        else if prefs.startTab == "layout" { state.showPage(0) }
        else if let page = state.page { state.showPage(page) } // the layout may have been edited since
        if prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        // Grow the window first, then animate the shape inside it.
        let closed = panel.frame.size
        withAnimation(reduceMotion ? nil : prefs.opens.opening) { state.open = true }
        if state.hud?.tab != nil { state.hud = nil } // what it announced is on screen now
        if closed != state.openSize { layout() }
        var outside = 0, typed = false
        closer?.invalidate()
        // Polling also covers file drags, which send no mouse-exited events.
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self else { return }
            let inside = pickingFiles || (state.voice.active && state.slots == [.voice]) || panel.frame.insetBy(dx: -8, dy: -8).contains(NSEvent.mouseLocation)
            // Keep it open while someone is typing in it, until they click somewhere else.
            let typing = panel.isKeyWindow && (state.typing || !state.query.isEmpty)
            if inside || (typed && !typing) { hold = false }
            typed = typing
            outside = inside || hold || typing || menuOpen || NSEvent.pressedMouseButtons != 0 ? 0 : outside + 1
            let slow = tab == .timer || (state.slots == [.voice] && !state.voice.problem.isEmpty) // time to read what happened
            if outside >= (slow ? 25 : 2) { close() }
        }
        RunLoop.main.add(timer, forMode: .common)
        closer = timer
    }

    private var pickingFiles: Bool { NSApp.modalWindow != nil }
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func close() {
        closer?.invalidate()
        if state.voice.active { state.voice.stop() } // closing it is also how to interrupt
        let seconds = reduceMotion ? 0 : Prefs.shared.opens.closing
        withAnimation(seconds > 0 ? .easeOut(duration: seconds) : nil) { state.open = false }
        (state.typing, state.query) = (false, "")
        if panel.isKeyWindow { // the only way to hand the keyboard back to the app in use
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
        state.mirrorOn = false // never leave the camera on, or turn it on from a stray hover
        closing = true // so closing under the pointer, by shortcut, doesn't open it straight back up
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 0.05) { [weak self] in
            self?.layout()
            self?.closing = false
        }
    }

    @objc func showSettings() {
        if settings == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(state: state)))
            window.title = "FreeGlyph Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            settingsClosed = NotificationCenter.default.publisher(for: NSWindow.willCloseNotification, object: window).sink { [weak self] _ in
                guard let self else { return }
                if state.shortcuts.recording != nil { state.shortcuts.stopRecording(); state.shortcuts.register() }
                settingsClosed = nil
                DispatchQueue.main.async {
                    self.settings = nil // free it; it is quick to rebuild
                    NSApp.hide(nil) // gives the keyboard back to the previous app; the notch itself can't hide
                }
            }
            window.center()
            settings = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if let flag = CommandLine.arguments.firstIndex(of: "--self-test") {
    selfTest(output: CommandLine.arguments.dropFirst(flag + 1).first)
    exit(0)
}
let delegate = AppDelegate()
app.delegate = delegate
app.run()
