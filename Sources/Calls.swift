import CoreAudio
import SwiftUI

struct Call: Equatable { let app: String, name: String, started: Date }

/// Notices a call by an app using the microphone and playing sound together, which needs no permission.
/// Costs nothing until something turns the microphone on.
final class Calls: ObservableObject {
    @Published private(set) var call: Call?
    @Published private(set) var muted = false
    var onStart: (Call) -> Void = { _ in }, onEnd: () -> Void = {}
    private var timer: Timer?, heard = Date.distantPast, waiting: (app: String, since: Date)?, last: Call?
    private var mic: AudioObjectID?, mutedMic: AudioObjectID?, listening = false
    private lazy var changed: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.micChanged() }

    var enabled = false {
        didSet {
            guard enabled != oldValue else { return }
            if enabled, !listening {
                listening = true
                if UserDefaults.standard.bool(forKey: "micMuted"), let mic = Audio.defaultInput { setMute(false, mic) } // left behind by a crash
                var address = Audio.address(kAudioHardwarePropertyDefaultInputDevice)
                AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, changed)
            }
            micChanged()
            if !enabled { end(); timer?.invalidate(); timer = nil }
        }
    }

    // shortcut: watches the default microphone only, so a call on another one isn't noticed; listen to every input device if that matters.
    private func micChanged() {
        let now = enabled ? Audio.defaultInput : nil
        if now != mic {
            var running = Audio.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
            if let mic { AudioObjectRemovePropertyListenerBlock(mic, &running, .main, changed) }
            if let now { AudioObjectAddPropertyListenerBlock(now, &running, .main, changed) }
            mic = now
            if let old = mutedMic, let now { setMute(false, old); setMute(true, now) } // a headset took over during a muted call
        }
        guard timer == nil, let mic, Audio.read(mic, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)) == 1 else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.update(Audio.talking()) }
        timer?.tolerance = 0.5
    }

    /// `app` is the one in a call right now, if any.
    func update(_ app: (id: String, name: String)?, now: Date = Date()) {
        if let mic { muted = Audio.read(mic, kAudioDevicePropertyMute, UInt32(0), kAudioObjectPropertyScopeInput) == 1 }
        if let app {
            heard = now
            guard call?.app != app.id else { return }
            // Dictation and sound effects are over sooner than this.
            guard let waiting, waiting.app == app.id else { return self.waiting = (app.id, now) }
            guard now.timeIntervalSince(waiting.since) >= 3 else { return }
            // Muting inside some apps turns the microphone off for a while. It is still the same call.
            let started = last.flatMap { $0.app == app.id && now.timeIntervalSince(ended) < 300 ? $0.started : nil } ?? waiting.since
            let new = Call(app: app.id, name: app.name, started: started)
            (call, self.waiting) = (new, nil)
            onStart(new)
        } else {
            waiting = nil
            if now.timeIntervalSince(heard) > 12 { end(now) }
            // Keep looking while the microphone is on: a meeting's lobby makes no sound yet.
            if call == nil, mic.flatMap({ Audio.read($0, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)) }) != 1 { timer?.invalidate(); timer = nil }
        }
    }
    private var ended = Date.distantPast
    private func end(_ now: Date = Date()) {
        waiting = nil
        if let mutedMic { setMute(false, mutedMic) } // never leave the microphone off after a call
        guard let call else { return }
        (last, ended, self.call) = (call, now, nil)
        onEnd()
    }
    func stop() { if let mutedMic { setMute(false, mutedMic) } }

    /// Turns the microphone itself off, so it works the same in every app.
    func toggleMute() {
        guard call != nil, let mic else { return }
        setMute(!muted, mic)
    }
    private func setMute(_ on: Bool, _ mic: AudioObjectID) {
        guard Audio.setMute(on, mic) else { return }
        (muted, mutedMic) = (on, on ? mic : nil)
        UserDefaults.standard.set(on, forKey: "micMuted")
    }
}

private enum Audio {
    static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    static func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T? {
        var value = initial, size = UInt32(MemoryLayout<T>.size), address = address(selector, scope)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }
    static var defaultInput: AudioObjectID? { read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, AudioObjectID(0)).flatMap { $0 == 0 ? nil : $0 } }
    static func setMute(_ on: Bool, _ mic: AudioObjectID) -> Bool {
        var value = UInt32(on ? 1 : 0), address = address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput)
        return AudioObjectSetPropertyData(mic, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }

    static func talking() -> (id: String, name: String)? {
        guard #available(macOS 14.2, *) else { return nil }
        var address = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return nil }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &processes) == noErr else { return nil }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        for process in processes where read(process, kAudioProcessPropertyIsRunningInput, UInt32(0)) == 1 && read(process, kAudioProcessPropertyIsRunningOutput, UInt32(0)) == 1 {
            guard let id = read(process, kAudioProcessPropertyBundleID, "" as CFString) as String?, let owner = callApp(id, among: apps.compactMap(\.bundleIdentifier)),
                  let app = apps.first(where: { $0.bundleIdentifier == owner }) else { continue }
            return (owner, app.localizedName ?? "a call")
        }
        return nil
    }
}

/// The app someone would recognise: "com.google.Chrome.helper" is Chrome, and FaceTime's sound comes from a system service.
func callApp(_ process: String, among apps: [String]) -> String? {
    let id = ["com.apple.avconferenced": "com.apple.FaceTime", "com.apple.WebKit.GPU": "com.apple.Safari"][process] ?? process
    return apps.filter { id == $0 || id.hasPrefix($0 + ".") }.max { $0.count < $1.count }
}

struct CallView: View {
    @ObservedObject var calls: Calls
    var body: some View {
        if let call = calls.call {
            HStack(spacing: 18) {
                AppIcon(app: call.app, size: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(call.name).font(.system(size: 20, weight: .semibold)).lineLimit(1)
                    Text(call.started, style: .timer).font(.system(size: 26, weight: .medium, design: .rounded)).monospacedDigit()
                    Text(calls.muted ? "Nobody can hear you" : "Microphone on").font(.system(size: 12)).foregroundStyle(calls.muted ? .orange : Theme.dim)
                }
                Spacer()
                Button { calls.toggleMute() } label: { Label(calls.muted ? "Unmute" : "Mute", systemImage: calls.muted ? "mic.fill" : "mic.slash.fill") }
                    .buttonStyle(PillStyle(primary: calls.muted)).help("Turns the microphone off for every app until the call ends")
                Button("Show") { NSRunningApplication.runningApplications(withBundleIdentifier: call.app).first?.activate(options: .activateAllWindows) }.buttonStyle(PillStyle()).help("Goes to \(call.name)")
            }
            .padding(.horizontal, 20).padding(.vertical, 16).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        } else { EmptyState(symbol: "phone.down.fill", title: "No call right now", detail: "Calls show up here by themselves.") }
    }
}
