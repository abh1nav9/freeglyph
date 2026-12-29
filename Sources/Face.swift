import SwiftUI
import UniformTypeIdentifiers

/// How the idle face looks and moves.
struct FaceLook: Equatable {
    enum Style: String, CaseIterable { case classic = "Classic", googly = "Googly", happy = "Happy", sleepy = "Sleepy", cat = "Cat", robot = "Robot", image = "Your own" }
    enum Pace: String, CaseIterable {
        case calm = "Calm", normal = "Normal", lively = "Lively"
        var seconds: Double { self == .calm ? 8 : self == .normal ? 4 : 1.8 }
    }
    var style = Style.classic, pace = Pace.normal, follow = true, blink = true, tricks = true, color = "#FFFFFF", image = ""
}

/// Two eyes, one on each side of the camera, for when nothing is going on.
/// Each move is a single short animation every few seconds, so the face costs next to nothing.
struct IdleFace: NSViewRepresentable {
    let wing: CGFloat, look: FaceLook

    final class Face: NSView {
        private(set) var eyes: [CALayer] = []
        private var pupils: [CALayer] = []
        var wing: CGFloat = 0
        var look = FaceLook() { didSet { if look != oldValue || eyes.isEmpty { build(); schedule() } } }
        private var timer: Timer?
        private var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

        override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true }
        required init?(coder: NSCoder) { fatalError() }
        override func layout() { super.layout(); without { place(.zero) } }
        override func viewDidMoveToWindow() { schedule(); if look.style == .image { build() } } // animations are dropped when the layer leaves a window
        private func without(_ work: () -> Void) { CATransaction.begin(); CATransaction.setDisableActions(true); work(); CATransaction.commit() }

        private func schedule() {
            timer?.invalidate()
            guard window != nil, !still, look.style != .image else { return }
            timer = Timer.scheduledTimer(withTimeInterval: look.pace.seconds, repeats: true) { [weak self] _ in self?.move() }
            timer?.tolerance = look.pace.seconds / 2
        }

        private func build() {
            without {
                layer?.sublayers?.forEach { $0.removeFromSuperlayer() }
                let color = (NSColor(hex: look.color) ?? .white).cgColor
                (eyes, pupils) = ([], [])
                for side in 0..<2 {
                    let eye = CAShapeLayer(), pupil = CAShapeLayer()
                    (eye.fillColor, pupil.fillColor, eye.contentsScale, pupil.contentsScale) = (color, .black, 2, 2)
                    func size(_ width: Double, _ height: Double) -> CGRect { eye.bounds = CGRect(x: 0, y: 0, width: width, height: height); return eye.bounds }
                    func addPupil(_ path: CGPath, _ size: CGSize) { pupil.bounds = CGRect(origin: .zero, size: size); pupil.path = path; eye.addSublayer(pupil); pupils.append(pupil) }
                    switch look.style {
                    case .classic: eye.path = CGPath(roundedRect: size(6, 11), cornerWidth: 3, cornerHeight: 3, transform: nil)
                    case .googly:
                        eye.path = CGPath(ellipseIn: size(15, 15), transform: nil)
                        addPupil(CGPath(ellipseIn: CGRect(x: 0, y: 0, width: 7, height: 7), transform: nil), CGSize(width: 7, height: 7))
                    case .happy:
                        let box = size(13, 7), arc = CGMutablePath()
                        arc.move(to: CGPoint(x: 1, y: 1))
                        arc.addQuadCurve(to: CGPoint(x: box.width - 1, y: 1), control: CGPoint(x: box.midX, y: 11))
                        (eye.path, eye.fillColor, eye.strokeColor, eye.lineWidth, eye.lineCap) = (arc, nil, color, 2.8, .round)
                    case .sleepy:
                        let box = size(14, 7), lid = CGMutablePath()
                        lid.addArc(center: CGPoint(x: box.midX, y: box.maxY), radius: 7, startAngle: .pi, endAngle: 0, clockwise: false)
                        lid.closeSubpath()
                        eye.path = lid
                        addPupil(CGPath(ellipseIn: CGRect(x: 0, y: 0, width: 5, height: 5), transform: nil), CGSize(width: 5, height: 5))
                    case .cat:
                        let box = size(16, 12), almond = CGMutablePath()
                        almond.move(to: CGPoint(x: 0, y: box.midY))
                        almond.addQuadCurve(to: CGPoint(x: box.maxX, y: box.midY), control: CGPoint(x: box.midX, y: 18))
                        almond.addQuadCurve(to: CGPoint(x: 0, y: box.midY), control: CGPoint(x: box.midX, y: -6))
                        eye.path = almond
                        addPupil(CGPath(ellipseIn: CGRect(x: 0, y: 0, width: 3.5, height: 10), transform: nil), CGSize(width: 3.5, height: 10))
                    case .robot:
                        eye.path = CGPath(roundedRect: size(13, 11), cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)
                        addPupil(CGPath(rect: CGRect(x: 0, y: 0, width: 4, height: 5), transform: nil), CGSize(width: 4, height: 5))
                    case .image:
                        guard let picture = FaceImage.load(look.image) else { break }
                        let ratio = Double(picture.frames[0].width) / Double(picture.frames[0].height)
                        _ = size(min(26, 26 * ratio), min(26, 26 / ratio))
                        eye.contents = picture.frames[0]
                        if side == 1 { eye.transform = CATransform3DMakeScale(-1, 1, 1) }
                        if !still, let motion = picture.animation { eye.add(motion, forKey: "frames") }
                    }
                    layer?.addSublayer(eye)
                    eyes.append(eye)
                }
                place(.zero)
            }
        }

        /// `look` runs from -1 to 1 in each direction.
        private func place(_ look: CGPoint) {
            for (eye, x) in zip(eyes, [wing / 2 + 2, bounds.width - wing / 2 - 2]) {
                eye.position = pupils.isEmpty ? CGPoint(x: x + look.x * 5, y: bounds.midY + look.y * 4) : CGPoint(x: x, y: bounds.midY)
            }
            for (pupil, eye) in zip(pupils, eyes) {
                let room = CGPoint(x: max(0, (eye.bounds.width - pupil.bounds.width) / 2 - 1.5), y: max(0, (eye.bounds.height - pupil.bounds.height) / 2 - 1.5))
                pupil.position = CGPoint(x: eye.bounds.midX + look.x * room.x, y: eye.bounds.midY + look.y * room.y + (self.look.style == .sleepy ? 1 : 0))
            }
        }

        private func move() {
            guard let window else { return }
            if look.follow {
                let pointer = NSEvent.mouseLocation, away = CGPoint(x: pointer.x - window.frame.midX, y: pointer.y - window.frame.midY), distance = max(1, hypot(away.x, away.y))
                CATransaction.begin()
                CATransaction.setAnimationDuration(0.35)
                CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
                place(CGPoint(x: away.x / distance, y: away.y / distance))
                CATransaction.commit()
            }
            switch Int.random(in: 0..<6) {
            case 0...2 where look.blink: eyes.forEach { Self.play($0, "transform.scale.y", [1, 0.1, 1], [0, 0.45, 1], 0.22) }
            case 3...4 where look.tricks: trick()
            default: break
            }
        }

        private static func play(_ layer: CALayer, _ path: String, _ values: [Double], _ times: [Double], _ seconds: Double, additive: Bool = false) {
            let move = CAKeyframeAnimation(keyPath: path)
            (move.values, move.keyTimes, move.duration, move.isAdditive) = (values, times.map { $0 as NSNumber }, seconds, additive)
            move.timingFunctions = values.dropFirst().map { _ in CAMediaTimingFunction(name: .easeInEaseOut) }
            layer.add(move, forKey: "trick")
        }
        private func trick() {
            switch look.style {
            case .classic: Self.play(eyes[Int.random(in: 0...1)], "transform.scale.y", [1, 0.1, 0.1, 1], [0, 0.3, 0.7, 1], 0.5) // a wink
            case .googly: // the pupils roll around once
                for pupil in pupils {
                    Self.play(pupil, "position.x", [0, 3, 0, -3, 0], [0, 0.25, 0.5, 0.75, 1], 0.8, additive: true)
                    let up = CAKeyframeAnimation(keyPath: "position.y")
                    (up.values, up.duration, up.isAdditive) = ([0, 2, 0, -2, 0], 0.8, true)
                    pupil.add(up, forKey: "roll")
                }
            case .happy: eyes.forEach { Self.play($0, "position.y", [0, 4, 0, 3, 0], [0, 0.25, 0.5, 0.75, 1], 0.7, additive: true) } // a hop
            case .sleepy: eyes.forEach { Self.play($0, "transform.scale.y", [1, 0.12, 0.12, 1], [0, 0.35, 0.75, 1], 2.4) } // nodding off
            case .cat: pupils.forEach { Self.play($0, "transform.scale.x", [1, 2.4, 2.4, 1], [0, 0.25, 0.7, 1], 1.6) } // sees something
            case .robot: pupils.forEach { Self.play($0, "position.x", [0, -3, 3, 0], [0, 0.3, 0.75, 1], 1, additive: true) } // a scan
            case .image: break
            }
        }
    }

    func makeNSView(context: Context) -> Face { Face(frame: .zero) }
    func updateNSView(_ view: Face, context: Context) {
        if view.wing != wing { view.wing = wing; view.needsLayout = true }
        view.look = look
    }
}

/// A picture or GIF chosen for the face. Core Animation plays it outside the app.
enum FaceImage {
    struct Failure: LocalizedError { let errorDescription: String? }
    static let folder = URL.applicationSupportDirectory.appending(path: "FreeGlyph")
    static let mostFrames = 150, largest = 20_000_000

    static func read(_ url: URL) -> (frames: [CGImage], animation: CAKeyframeAnimation?)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        var frames: [CGImage] = [], delays: [Double] = []
        for index in 0..<min(mostFrames, CGImageSourceGetCount(source)) {
            guard let frame = CGImageSourceCreateThumbnailAtIndex(source, index, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 60, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { continue }
            let all = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
            let timing = [kCGImagePropertyGIFDictionary, kCGImagePropertyPNGDictionary, kCGImagePropertyWebPDictionary].lazy.compactMap { all[$0] as? [CFString: Any] }.first ?? [:]
            let delay = timing[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? timing[kCGImagePropertyGIFDelayTime] as? Double ?? 0.1
            frames.append(frame)
            delays.append(delay < 0.02 ? 0.1 : delay) // browsers do the same with zero delays
        }
        guard !frames.isEmpty else { return nil }
        guard frames.count > 1 else { return (frames, nil) }
        let total = delays.reduce(0, +), motion = CAKeyframeAnimation(keyPath: "contents")
        motion.values = frames
        motion.keyTimes = delays.reduce(into: [0.0]) { $0.append($0.last! + $1 / total) }.map { min(1, $0) as NSNumber }
        (motion.calculationMode, motion.duration, motion.repeatCount) = (.discrete, total, .infinity)
        return (frames, motion)
    }
    static func load(_ name: String) -> (frames: [CGImage], animation: CAKeyframeAnimation?)? { name.isEmpty ? nil : read(folder.appending(path: name)) }

    /// Keeps a copy, so the original can be moved or deleted. Returns the copy's name.
    static func keep(_ url: URL, replacing old: String) throws -> String {
        guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= largest else { throw Failure(errorDescription: "Choose a picture smaller than 20 MB.") }
        guard read(url) != nil else { throw Failure(errorDescription: "That picture couldn't be read.") }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let name = "Face-\(UUID().uuidString)"
        try FileManager.default.copyItem(at: url, to: folder.appending(path: name))
        if old.hasPrefix("Face-") { try? FileManager.default.removeItem(at: folder.appending(path: old)) }
        return name
    }
}

struct AnimationSettings: View {
    @ObservedObject var prefs = Prefs.shared
    var body: some View {
        Form {
            Section {
                Toggle(isOn: $prefs.face) { Text("Show a face when nothing is playing"); Text("One eye on each side of the camera.") }
                if prefs.face {
                    IdleFace(wing: 60, look: prefs.look).frame(width: 260, height: 34)
                        .background(.black, in: UnevenRoundedRectangle(bottomLeadingRadius: 10, bottomTrailingRadius: 10))
                        .frame(maxWidth: .infinity).padding(.vertical, 6).accessibilityLabel("Preview of the \(prefs.faceStyle.rawValue) face")
                    Picker("Face", selection: $prefs.faceStyle) { ForEach(FaceLook.Style.allCases, id: \.self) { Text($0.rawValue) } }
                    if prefs.faceStyle == .image {
                        LabeledContent { Button(prefs.faceImage.isEmpty ? "Choose…" : "Change…", action: choose) } label: { Text("Picture or GIF"); Text("GIF, animated PNG or WebP, or any still picture. Small square ones look best.") }
                    } else {
                        ColorPicker("Colour", selection: Binding(get: { Color(nsColor: NSColor(hex: prefs.faceColor) ?? .white) }, set: { prefs.faceColor = NSColor($0).hex }), supportsOpacity: false)
                        Picker("Speed", selection: $prefs.facePace) { ForEach(FaceLook.Pace.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented)
                        Toggle("Look at the pointer", isOn: $prefs.faceFollow)
                        Toggle("Blink", isOn: $prefs.faceBlink)
                        Toggle("Tricks, such as winks and hops", isOn: $prefs.faceTricks)
                    }
                }
            }
            Section {
                Picker("Opening the notch", selection: $prefs.opens) { ForEach(Prefs.Opens.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented)
            } footer: { if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { Text("Reduce Motion is on in macOS, so nothing moves.").font(.caption).foregroundStyle(.secondary) } }
        }
    }
    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.gif, .png, .webP, .heic, .jpeg]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { prefs.faceImage = try FaceImage.keep(url, replacing: prefs.faceImage) } catch { NSAlert(error: error).runModal() }
    }
}
