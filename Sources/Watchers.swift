import AppKit
import Vision

/// Calls back when something in a folder changes.
final class FolderWatch {
    private let source: DispatchSourceFileSystemObject
    /// nil when the folder is missing or macOS doesn't allow opening it.
    init?(_ folder: URL, changed: @escaping () -> Void) {
        let file = open(folder.path, O_EVTONLY)
        guard file >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: .write, queue: .main)
        source.setEventHandler(handler: changed)
        source.setCancelHandler { close(file) }
        source.resume()
    }
    deinit { source.cancel() }
}

/// Reports each new screenshot or screen recording, wherever macOS is set to save them.
final class Screenshots: ObservableObject {
    @Published private(set) var blocked = false
    var onNew: (URL) -> Void = { _ in }
    private var watch: FolderWatch?, since = Date(), seen: Set<String> = []
    private let chosen: URL?
    init(folder: URL? = nil) { chosen = folder }

    var folder: URL {
        let saved = CFPreferencesCopyAppValue("location" as CFString, "com.apple.screencapture" as CFString) as? String
        return chosen ?? saved.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) } ?? .desktopDirectory
    }

    var enabled = false {
        didSet {
            guard enabled != oldValue else { return }
            watch = nil
            guard enabled else { return blocked = false }
            (since, seen) = (Date(), [])
            watch = FolderWatch(folder) { [weak self] in
                self?.check()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.check() } // the mark can follow just after the file
            }
            blocked = watch == nil
        }
    }

    private func check() {
        guard enabled else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles)) ?? []
        for url in files where !seen.contains(url.path) {
            guard let made = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate, made >= since else { continue }
            // macOS marks its own screenshots, so other new files in the same folder are left alone.
            guard getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0 else { continue }
            seen.insert(url.path)
            onNew(url)
        }
    }
}

struct Download: Identifiable {
    let id = UUID()
    let progress: Progress
    let started = Date()
    var fraction = 0.0
    var name: String {
        guard let url = progress.fileURL else { return "Download" } // Chrome doesn't always say
        let name = Downloads.partial(url) ? url.deletingPathExtension().lastPathComponent : url.lastPathComponent
        return name.hasPrefix("Unconfirmed") ? "Download" : name // Chrome's temporary name
    }
    var size: String { progress.totalUnitCount > 0 ? byteText(Double(progress.totalUnitCount)) : byteText(Double(progress.completedUnitCount)) }
}

/// Follows downloads through the progress that browsers publish for Finder.
final class Downloads: ObservableObject {
    @Published private(set) var items: [Download] = []
    var onDone: (URL) -> Void = { _ in }
    private var token: Any?, timer: Timer?, reported: Set<UInt64> = []
    private let folder: URL
    init(folder: URL = .downloadsDirectory) { self.folder = folder }

    /// All running downloads as one number.
    var fraction: Double { items.isEmpty ? 0 : items.map(\.fraction).reduce(0, +) / Double(items.count) }

    var enabled = false {
        didSet {
            guard enabled != oldValue else { return }
            if let token { Progress.removeSubscriber(token) }
            token = nil
            guard enabled else { return finishAll() }
            token = Progress.addSubscriber(forFileURL: folder) { [weak self] progress in
                let item = Download(progress: progress)
                self?.begin(item)
                return { [weak self] in self?.end(item.id) }
            }
        }
    }

    private func begin(_ item: Download) {
        items.append(item)
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.update() }
    }
    private func update() {
        items = items.map { item in
            var item = item
            item.fraction = item.progress.isIndeterminate ? 0 : min(1, max(0, item.progress.fractionCompleted))
            return item
        }
    }
    private func end(_ id: UUID) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        items.removeAll { $0.id == id }
        if items.isEmpty { finishAll() }
        guard !item.progress.isCancelled else { return }
        // The browser gives the file its final name just after it reports the end.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            for file in Self.arrived(in: folder, since: item.started - 5) where reported.insert(file.id).inserted { onDone(file.url) }
        }
    }
    private func finishAll() { items = []; timer?.invalidate(); timer = nil }

    static func partial(_ url: URL) -> Bool { ["crdownload", "download", "part"].contains(url.pathExtension) }
    /// Finished downloads. Browsers mark what they save, so other new files in the folder are left alone.
    static func arrived(in folder: URL, since: Date) -> [(url: URL, id: UInt64)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return files.compactMap { url in
            guard !partial(url), getxattr(url.path, "com.apple.quarantine", nil, 0, 0, 0) > 0, let info = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let id = info[.systemFileNumber] as? UInt64, let changed = info[.modificationDate] as? Date, let made = info[.creationDate] as? Date, max(changed, made) >= since else { return nil }
            return (url, id)
        }
    }
}

/// Select part of the screen and get its text. Everything happens on this Mac, and the picture is deleted straight away.
enum ScreenText {
    /// Gives nil when cancelled and empty text when there was none. `quick` means a rougher reading that may mix up letters.
    static func grab(reading: @escaping () -> Void, _ done: @escaping ((text: String, quick: Bool)?) -> Void) {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("FreeGlyph-\(UUID().uuidString).png")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-i", "-x", file.path]
        process.terminationHandler = { _ in
            let picture = try? Data(contentsOf: file) // no file when cancelled with Escape
            try? FileManager.default.removeItem(at: file)
            if picture != nil { DispatchQueue.main.async(execute: reading) }
            let result = picture.map { read($0) }
            DispatchQueue.main.async { done(result) }
        }
        do { try process.run() } catch { NSLog("FreeGlyph: couldn't start a screen selection: \(error.localizedDescription)"); done(nil) }
    }

    /// The first accurate reading makes macOS prepare its model, which can take a minute. Until then, the quick one steps in.
    static func read(_ picture: Data, patience: Double = 4) -> (text: String, quick: Bool) {
        let quick = recognize(picture, .fast) ?? "" // first, because it can't start while the model is being prepared
        var accurate: String?
        let ready = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async { accurate = recognize(picture, .accurate); ready.signal() }
        if ready.wait(timeout: .now() + patience) == .success, let accurate { return (accurate, false) }
        return (quick, true)
    }
    static func recognize(_ picture: Data, _ level: VNRequestTextRecognitionLevel) -> String? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        request.automaticallyDetectsLanguage = true
        do { try VNImageRequestHandler(data: picture).perform([request]) } catch { NSLog("FreeGlyph: couldn't read text: \(error.localizedDescription)"); return nil }
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}
