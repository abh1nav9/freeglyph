import AppKit
import Carbon.HIToolbox
import CoreAudio
import SwiftUI

struct Hud: Equatable { let symbol: String, level: Double?; var label: String?; var warning = false
    var detail: String? // shown on the right in place of the percentage
    var tab: Tab? // what opening the notch shows while this is up
}

/// Main output volume. Every call fails on devices without software volume, such as many HDMI displays.
enum Volume {
    static func device() -> AudioObjectID? {
        var id = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr ? id : nil
    }
    static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }
    private static let mainVolume = AudioObjectPropertySelector(0x766D_7663) // 'vmvc', the virtual main volume

    private static func read<T>(_ selector: AudioObjectPropertySelector, _ initial: T) -> T? {
        guard let device = device() else { return nil }
        var value = initial, size = UInt32(MemoryLayout<T>.size), address = address(selector)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
    }
    private static func write<T>(_ selector: AudioObjectPropertySelector, _ value: T) -> Bool {
        guard let device = device() else { return false }
        var value = value, address = address(selector)
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value) == noErr
    }

    static let watched = [mainVolume, kAudioDevicePropertyMute]
    static var hud: Hud? { level.map { muted || $0 == 0 ? Hud(symbol: "speaker.slash.fill", level: 0) : Hud(symbol: "speaker.wave.2.fill", level: Double($0)) } }
    static var level: Float? { read(mainVolume, Float(0)) }
    static var muted: Bool { read(kAudioDevicePropertyMute, UInt32(0)) == 1 }
    static func setLevel(_ value: Float) -> Bool { write(mainVolume, value) }
    static func setMuted(_ value: Bool) -> Bool { write(kAudioDevicePropertyMute, UInt32(value ? 1 : 0)) }
}

/// Notices Bluetooth headphones through the sound system, which needs no Bluetooth permission.
final class Headphones {
    var onConnect: (Hud) -> Void = { _ in }
    private var known: Set<String> = [], pending: DispatchWorkItem?

    func start() {
        known = Set(Self.connected().map(\.id))
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            // The list changes several times while headphones connect or switch between music and calls.
            self?.pending?.cancel()
            let work = DispatchWorkItem { self?.check() }
            self?.pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
        }
    }

    private func check() {
        let now = Self.connected(), new = now.first { !known.contains($0.id) }
        known = Set(now.map(\.id))
        guard let new else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let level = Self.report().flatMap { headphoneLevel($0, address: new.id) }, (symbol, name) = headphoneKind(new.name)
            DispatchQueue.main.async { self?.onConnect(Hud(symbol: symbol, level: level, label: name, detail: level == nil ? "Connected" : nil)) }
        }
    }

    private static func report() -> Data? {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        return try? pipe.fileHandleForReading.readToEnd()
    }

    /// The id is the device's address, as in "AA-BB-CC-DD-EE-FF".
    static func connected() -> [(id: String, name: String)] {
        func read<T>(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T) -> T? {
            var value = initial, size = UInt32(MemoryLayout<T>.size)
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
        }
        func text(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
            read(device, selector, Unmanaged<CFString>?.none).flatMap { $0?.takeRetainedValue() as String? }
        }
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &devices) == noErr else { return [] }
        return devices.compactMap { device in
            guard read(device, kAudioDevicePropertyTransportType, UInt32(0)) == kAudioDeviceTransportTypeBluetooth,
                  let id = text(device, kAudioDevicePropertyDeviceUID), id.hasSuffix(":output"), let name = text(device, kAudioObjectPropertyName) else { return nil }
            return (String(id.dropLast(7)), name)
        }
    }
}

/// Built-in display brightness. macOS has no public API for it, so a missing function just means "not handled".
enum Brightness {
    private static let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static var display: CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &count)
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }
    static var level: Float? {
        typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
        guard let display, let library, let f = dlsym(library, "DisplayServicesGetBrightness") else { return nil }
        var value: Float = 0
        return unsafeBitCast(f, to: Get.self)(display, &value) == 0 ? value : nil
    }
    static func follow(_ context: UnsafeMutableRawPointer, _ changed: @escaping CFNotificationCallback) {
        typealias Register = @convention(c) (CGDirectDisplayID, UnsafeMutableRawPointer, CFNotificationCallback) -> Int32
        guard let display, let library, let f = dlsym(library, "DisplayServicesRegisterForBrightnessChangeNotifications") else { return }
        _ = unsafeBitCast(f, to: Register.self)(display, context, changed)
    }
    static func setLevel(_ value: Float) -> Bool {
        typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
        guard let display, let library, let f = dlsym(library, "DisplayServicesSetBrightness") else { return false }
        return unsafeBitCast(f, to: Set.self)(display, value) == 0
    }
}

/// Reports volume and brightness changes, however they were made. Needs no permission.
final class Levels {
    var show: (Hud) -> Void = { _ in }
    var enabled = false { didSet { if enabled, !started { start() } } }
    private var started = false, device = AudioObjectID(0), sound: Hud?
    private var light: Float = 0, base: Float = 0, baseTime = Date.distantPast, shown = Date.distantPast
    private var context: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() } // this object lives as long as the app

    private static let heard: AudioObjectPropertyListenerProc = { _, _, _, context in
        let levels = Unmanaged<Levels>.fromOpaque(context!).takeUnretainedValue()
        DispatchQueue.main.async { levels.soundChanged() }
        return noErr
    }

    private func start() {
        started = true
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListener(AudioObjectID(kAudioObjectSystemObject), &address, Self.heard, context)
        soundChanged()
        light = Brightness.level ?? 0
        // shortcut: opened with the lid shut there is no built-in display to follow, so brightness is missed until the next launch
        Brightness.follow(context) { _, context, _, _, _ in
            let levels = Unmanaged<Levels>.fromOpaque(context!).takeUnretainedValue()
            DispatchQueue.main.async { levels.lightChanged() }
        }
    }

    private func soundChanged() {
        let now = Volume.device() ?? 0, hud = Volume.hud
        if now != device { // another output was chosen: follow it, without announcing its volume
            for selector in Volume.watched {
                var address = Volume.address(selector)
                AudioObjectRemovePropertyListener(device, &address, Self.heard, context)
                AudioObjectAddPropertyListener(now, &address, Self.heard, context)
            }
            device = now
        } else if enabled, let hud, hud != sound { show(hud) }
        sound = hud
    }

    private func lightChanged() {
        guard let level = Brightness.level else { return }
        if Date().timeIntervalSince(baseTime) > 0.3 { base = light; baseTime = Date() }
        light = level
        // macOS also drifts slowly with the light in the room, which isn't worth announcing.
        guard enabled, Self.deliberate(from: base, to: level) || Date().timeIntervalSince(shown) < 1 else { return }
        shown = Date()
        show(Hud(symbol: "sun.max.fill", level: Double(level)))
    }
    /// Whether brightness moved this far within 0.3 seconds because someone changed it. One key press is 0.0625.
    static func deliberate(from: Float, to: Float) -> Bool { abs(to - from) > 0.03 }
}

/// Permission to press keys for you and to answer the volume and brightness keys.
enum Accessibility {
    static let changed = Notification.Name("com.apple.accessibility.api")
    static var allowed: Bool { AXIsProcessTrusted() }
    static func ask() {
        guard !allowed, let id = Bundle.main.bundleIdentifier else { return }
        // Access belongs to one exact build. After an update the old entry stays in the list, switched on but useless,
        // and stops macOS from asking again.
        let reset = Process()
        reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        reset.arguments = ["reset", "Accessibility", id]
        reset.standardOutput = FileHandle.nullDevice
        if (try? reset.run()) != nil { reset.waitUntilExit() }
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
}

/// Handles the volume and brightness keys itself so macOS doesn't draw its own overlay. Needs Accessibility access.
/// Any key it can't act on goes through to macOS untouched.
final class MediaKeys {
    var show: (Hud) -> Void = { _ in }
    var paused = false // on the lock screen, where our overlay isn't visible
    private var tap: CFMachPort?, swallowed: Set<Int> = []
    var enabled = false { didSet { update() } }

    /// Call again when Accessibility access changes.
    func update() {
        if enabled, Accessibility.allowed { if tap == nil { start() } }
        else if let tap { CFMachPortInvalidate(tap); self.tap = nil }
    }

    private func start() {
        let callback: CGEventTapCallBack = { _, type, event, context in
            let keys = Unmanaged<MediaKeys>.fromOpaque(context!).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = keys.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            } else if let event = NSEvent(cgEvent: event), keys.handle(event) { return nil }
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: 1 << NSEvent.EventType.systemDefined.rawValue,
                                          callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        self.tap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
    }

    static func decode(_ event: NSEvent) -> (key: Int, down: Bool)? {
        guard event.type == .systemDefined, event.subtype.rawValue == 8 else { return nil }
        return ((event.data1 >> 16) & 0xFFFF, (event.data1 >> 8) & 0xFF == 0xA)
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard !paused, let (key, down) = Self.decode(event) else { return false }
        if !down { return swallowed.remove(key) != nil }
        let option = event.modifierFlags.contains(.option), shift = event.modifierFlags.contains(.shift)
        if option && !shift { return false } // macOS opens the matching settings pane
        guard let hud = adjust(key, step: option ? 1 / 64 : 1 / 16) else { return false }
        swallowed.insert(key)
        show(hud)
        return true
    }

    private func adjust(_ key: Int, step: Float) -> Hud? {
        switch Int32(key) {
        case NX_KEYTYPE_SOUND_UP, NX_KEYTYPE_SOUND_DOWN:
            guard let now = Volume.level else { return nil }
            let up = Int32(key) == NX_KEYTYPE_SOUND_UP, level = min(1, max(0, now + (up ? step : -step)))
            guard Volume.setLevel(level) else { return nil }
            if up && Volume.muted { _ = Volume.setMuted(false) }
            return Volume.hud
        case NX_KEYTYPE_MUTE:
            let mute = !Volume.muted
            return Volume.setMuted(mute) ? Volume.hud : nil
        case NX_KEYTYPE_BRIGHTNESS_UP, NX_KEYTYPE_BRIGHTNESS_DOWN:
            guard let now = Brightness.level else { return nil }
            let level = min(1, max(0, now + (Int32(key) == NX_KEYTYPE_BRIGHTNESS_UP ? step : -step)))
            return Brightness.setLevel(level) ? Hud(symbol: "sun.max.fill", level: Double(level)) : nil
        default: return nil
        }
    }
}

/// System-wide keyboard shortcuts. These need no permission.
final class Shortcuts: ObservableObject {
    enum Action: String, CaseIterable { case toggle = "Open or close", play = "Play or pause", next = "Next track", previous = "Previous track", clipboard = "Show clipboard", text = "Copy text from the screen", mute = "Mute the microphone in a call", talk = "Talk to the assistant" }
    struct Combo: Codable, Equatable { let key: UInt32, modifiers: UInt32, label: String }

    @Published private(set) var combos: [String: Combo] = UserDefaults.standard.data(forKey: "shortcuts")
        .flatMap { try? JSONDecoder().decode([String: Combo].self, from: $0) }
        ?? [Action.toggle.rawValue: Combo(key: UInt32(kVK_ANSI_G), modifiers: UInt32(controlKey | optionKey), label: "⌃⌥G"),
            Action.clipboard.rawValue: Combo(key: UInt32(kVK_ANSI_V), modifiers: UInt32(controlKey | optionKey), label: "⌃⌥V"),
            Action.text.rawValue: Combo(key: UInt32(kVK_ANSI_T), modifiers: UInt32(controlKey | optionKey), label: "⌃⌥T"),
            Action.mute.rawValue: Combo(key: UInt32(kVK_ANSI_M), modifiers: UInt32(controlKey | optionKey), label: "⌃⌥M"),
            Action.talk.rawValue: Combo(key: UInt32(kVK_ANSI_A), modifiers: UInt32(controlKey | optionKey), label: "⌃⌥A")]
    @Published private(set) var recording: Action?
    @Published private(set) var message = ""
    var perform: (Action) -> Void = { _ in }
    private var active: [EventHotKeyRef] = [], monitor: Any?, installed = false

    func register() {
        if !installed {
            installed = true
            var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                let actions = Action.allCases
                if Int(id.id) < actions.count { Unmanaged<Shortcuts>.fromOpaque(context!).takeUnretainedValue().perform(actions[Int(id.id)]) }
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), nil)
        }
        unregister()
        message = ""
        for (index, action) in Action.allCases.enumerated() {
            guard let combo = combos[action.rawValue] else { continue }
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(combo.key, combo.modifiers, EventHotKeyID(signature: 0x4647_4C59, id: UInt32(index)), GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { active.append(ref) } else { message = "\(combo.label) is already in use" }
        }
    }
    private func unregister() { active.forEach { UnregisterEventHotKey($0) }; active = [] }

    func record(_ action: Action) {
        stopRecording()
        unregister() // so an existing shortcut can be pressed again
        recording = action
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            switch Int(event.keyCode) {
            case kVK_Escape: break
            case kVK_Delete: save(nil, for: action)
            default:
                guard let combo = Self.combo(event) else { NSSound.beep(); return nil }
                save(combo, for: action)
            }
            stopRecording()
            register()
            return nil
        }
    }
    func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
    }
    private func save(_ combo: Combo?, for action: Action) {
        if let combo, let old = combos.first(where: { $0.value.key == combo.key && $0.value.modifiers == combo.modifiers }) { combos[old.key] = nil }
        combos[action.rawValue] = combo
        UserDefaults.standard.set(try? JSONEncoder().encode(combos), forKey: "shortcuts")
    }

    /// nil unless Command, Control or Option is held, so a shortcut can't swallow normal typing.
    static func combo(_ event: NSEvent) -> Combo? {
        let flags = event.modifierFlags
        guard !flags.isDisjoint(with: [.command, .control, .option]) else { return nil }
        var modifiers = 0, label = ""
        for (flag, carbon, sign) in [(NSEvent.ModifierFlags.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")]
        where flags.contains(flag) { modifiers |= carbon; label += sign }
        let names = [kVK_Space: "Space", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Return: "↩", kVK_Tab: "⇥"]
        label += names[Int(event.keyCode)] ?? event.charactersIgnoringModifiers?.uppercased() ?? "?"
        return Combo(key: UInt32(event.keyCode), modifiers: UInt32(modifiers), label: label)
    }
}

/// A separate music-only window for the lock screen, so files, calendar and camera can't be reached there.
/// Normal windows can't appear above the lock screen; this puts one in a higher window-server space.
final class LockScreen {
    private let media: Media
    private var panel: NSPanel?
    private static let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static func function<T>(_ name: String, _ type: T.Type) -> T? {
        library.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) }
    }
    private static let space: (connection: Int32, id: UInt64)? = {
        guard let connect = function("SLSMainConnectionID", (@convention(c) () -> Int32).self),
              let create = function("SLSSpaceCreate", (@convention(c) (Int32, Int32, UnsafeRawPointer?) -> UInt64).self),
              let setLevel = function("SLSSpaceSetAbsoluteLevel", (@convention(c) (Int32, UInt64, Int32) -> Int32).self),
              let show = function("SLSShowSpaces", (@convention(c) (Int32, CFArray) -> Int32).self) else { return nil }
        let connection = connect(), id = create(connection, 1, nil)
        _ = setLevel(connection, id, 400) // above the lock screen's own space
        _ = show(connection, [id] as CFArray)
        return (connection, id)
    }()

    init(media: Media) { self.media = media }

    func show() {
        hide()
        guard !media.title.isEmpty, let screen = NSScreen.main, let space = Self.space,
              let move = Self.function("SLSSpaceAddWindowsAndRemoveFromSpaces", (@convention(c) (Int32, UInt64, CFArray, Int32) -> Int32).self) else { return }
        let size = CGSize(width: 400, height: 210)
        let panel = NSPanel(contentRect: NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.minY + screen.frame.height * 0.22, width: size.width, height: size.height),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hidesOnDeactivate = false
        let view = FirstClickHostingView(rootView: MusicCard(media: media).padding(20).frame(width: size.width, height: size.height)
            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 24)).foregroundStyle(.white).environment(\.colorScheme, .dark))
        view.sizingOptions = []
        panel.contentView = view
        panel.orderFrontRegardless()
        self.panel = panel
        _ = move(space.connection, space.id, [panel.windowNumber] as CFArray, 7) // the result is 3 even when it works
    }
    func hide() { panel?.close(); panel = nil }
}

class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Looks for a newer GitHub release. It never installs by itself: without a Developer ID there is no
/// signature that would prove a downloaded app is genuine, so the user gets the release page.
final class Updates: ObservableObject {
    @Published private(set) var available: String?
    @Published private(set) var message = ""
    let repo = Bundle.main.object(forInfoDictionaryKey: "FreeGlyphUpdateRepo") as? String ?? ""
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    static func isNewer(_ tag: String, than version: String) -> Bool {
        tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV")).compare(version, options: .numeric) == .orderedDescending
    }
    @MainActor func check() async {
        struct Release: Decodable { let tag_name: String }
        guard !repo.isEmpty else { return }
        do {
            let release: Release = try await getJSON("https://api.github.com/repos/\(repo)/releases/latest", [:])
            available = Self.isNewer(release.tag_name, than: version) ? release.tag_name : nil
            message = available == nil ? "You have the latest version" : ""
        } catch { message = "Couldn't check for updates" }
    }
    func openDownload() { NSWorkspace.shared.open(URL(string: "https://github.com/\(repo)/releases/latest")!) }
}

/// Pastes into whichever app has the keyboard, by pressing Command-V for you. Needs Accessibility access.
enum Paste {
    static func press() {
        let source = CGEventSource(stateID: .privateState) // ignores keys still held from a shortcut
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cgSessionEventTap)
        }
    }

    /// The key that types "v" with Command held. It moves on layouts such as Dvorak.
    static var key: CGKeyCode {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(), let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return CGKeyCode(kVK_ANSI_V) }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        return data.withUnsafeBytes { bytes in
            let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress!
            return (0..<128).first { code in
                var dead: UInt32 = 0, length = 0, character: UniChar = 0
                UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8), UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 1, &length, &character)
                return length == 1 && character == 118
            } ?? CGKeyCode(kVK_ANSI_V)
        }
    }
}
