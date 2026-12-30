import AVFoundation
import SwiftUI

/// What the assistant's face shows. The model picks one of the `spoken` ones with each answer.
enum Mood: String, CaseIterable {
    case resting, listening, thinking, calm, happy, excited, caring, playful, unsure
    static let spoken: [Mood] = [.calm, .happy, .excited, .caring, .playful, .unsure]
}

/// How far each part of the face is from neutral.
struct Expression: Equatable {
    var eyes = 1.0, wink = 0.0, squint = 0.0, x = 0.0, y = 0.0, left = 0.0, right = 0.0, worry = 0.0, smile = 0.35, open = 0.0, blush = 0.0, tilt = 0.0

    static func of(_ mood: Mood) -> Expression {
        switch mood {
        case .resting: Expression()
        case .calm: Expression(left: 0.15, right: 0.15, smile: 0.45)
        case .listening: Expression(eyes: 1.15, left: 0.5, right: 0.5, smile: 0.4, tilt: 4)
        case .thinking: Expression(eyes: 0.95, x: -0.6, y: 0.8, left: 0.9, right: 0.1, smile: 0.05, tilt: -4)
        case .happy: Expression(squint: 1, left: 0.4, right: 0.4, smile: 1, blush: 0.8)
        case .excited: Expression(eyes: 1.25, left: 1, right: 1, smile: 0.9, open: 0.35, blush: 0.6)
        case .caring: Expression(eyes: 0.85, y: -0.2, left: 0.3, right: 0.3, worry: 1, smile: 0.15, blush: 0.2, tilt: 6)
        case .playful: Expression(wink: 1, left: 0.6, right: -0.1, smile: 0.95, blush: 0.5, tilt: -6)
        case .unsure: Expression(eyes: 0.9, x: 0.7, y: 0.2, left: 0.8, right: -0.2, worry: 0.4, smile: -0.35, tilt: 3)
        }
    }
    private static let parts: [WritableKeyPath<Expression, Double>] = [\.eyes, \.wink, \.squint, \.x, \.y, \.left, \.right, \.worry, \.smile, \.open, \.blush, \.tilt]
    /// `amount` 0 stays, 1 arrives.
    func moved(toward target: Expression, by amount: Double) -> Expression {
        Self.parts.reduce(into: self) { $0[keyPath: $1] += (target[keyPath: $1] - $0[keyPath: $1]) * amount }
    }
}

/// Follows the words as they are spoken, so the mouth can move with them.
final class Lips: NSObject, AVSpeechSynthesizerDelegate {
    private var began = Date.distantPast, letters = 0
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange, utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { (self.began, self.letters) = (Date(), range.length) }
    }
    func open(at now: Date) -> Double {
        let time = now.timeIntervalSince(began)
        return time >= 0 && time < 0.08 + 0.06 * Double(min(letters, 14)) ? 0.25 + 0.75 * abs(sin(time * 15)) : 0
    }
}

struct Companion: View {
    enum Mouth: String, CaseIterable { case automatic = "Matches the face", smile = "Smile", cat = "Cat", bars = "Bars", none = "None" }
    enum Strength: String, CaseIterable {
        case subtle = "Subtle", normal = "Normal", big = "Big"
        var amount: Double { self == .subtle ? 0.55 : self == .normal ? 1 : 1.35 }
    }
    let mood: Mood, lips: Lips
    @ObservedObject var prefs = Prefs.shared
    @StateObject private var pose = Pose()
    /// Changes every frame, so nothing observes it.
    private final class Pose: ObservableObject { var now = Expression(), last = Date.distantPast }
    private var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { time in
            let face = step(to: time.date), open = still ? 0 : lips.open(at: time.date)
            Group {
                if prefs.faceStyle == .image, !prefs.faceImage.isEmpty { Picture(name: prefs.faceImage).padding(10).scaleEffect(1 + 0.06 * open) }
                else { Canvas { context, size in draw(context, size, face, max(open, face.open), time.date.timeIntervalSinceReferenceDate) } }
            }
            .background(.black, in: RoundedRectangle(cornerRadius: 34, style: .continuous))
            .rotationEffect(.degrees(face.tilt)).offset(y: -3 * open)
        }
        .frame(width: 148, height: 118).accessibilityHidden(true)
    }

    private func step(to date: Date) -> Expression {
        var target = Expression().moved(toward: .of(mood), by: prefs.voiceStrength.amount)
        guard !still else { return target }
        let time = date.timeIntervalSinceReferenceDate, pace = prefs.facePace.seconds
        if mood == .thinking { target.x += 0.5 * sin(time * 1.3) }
        if mood == .resting, prefs.faceFollow, let screen = NSScreen.main {
            let pointer = NSEvent.mouseLocation, x = pointer.x - screen.frame.midX, y = pointer.y - screen.frame.maxY, far = max(1, hypot(x, y))
            (target.x, target.y) = (x / far, y / far)
        }
        // A blink every few seconds, at uneven times.
        let turn = (time / pace).rounded(.down), into = time - turn * pace - abs(sin(turn * 12.9)) * (pace - 0.3)
        if prefs.faceBlink, into > 0, into < 0.13 { target.eyes = 0 }
        let passed = min(0.2, date.timeIntervalSince(pose.last))
        pose.last = date
        pose.now = pose.now.moved(toward: target, by: 1 - exp(-passed * (target.eyes == 0 ? 40 : 11)))
        return pose.now
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, _ face: Expression, _ open: Double, _ time: Double) {
        let color = GraphicsContext.Shading.color(Color(nsColor: NSColor(hex: prefs.faceColor) ?? .white)), style = prefs.faceStyle
        let line = StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round), middle = CGPoint(x: size.width / 2, y: size.height / 2)
        func ellipse(_ width: Double, _ height: Double, x: Double = 0, y: Double = 0) -> Path { Path(ellipseIn: CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)) }
        func curve(_ half: Double, _ bend: Double) -> Path { Path { $0.move(to: CGPoint(x: -half, y: 0)); $0.addQuadCurve(to: CGPoint(x: half, y: 0), control: CGPoint(x: 0, y: bend)) } }

        for side in [-1.0, 1] {
            var eye = context
            let solid = [.classic, .happy, .image].contains(style) // without pupils, the whole eye looks around
            eye.translateBy(x: middle.x + side * 30 + (solid ? face.x * 7 : 0), y: middle.y - 8 - (solid ? face.y * 6 : 0))
            let height = max(0, face.eyes * (side > 0 ? 1 - face.wink : 1)), far = max(1, hypot(face.x, face.y)), pupil = CGPoint(x: face.x / far, y: -face.y / far)
            if height < 0.2 { eye.stroke(curve(11, side > 0 && face.wink > 0.5 ? -10 : 0), with: color, style: line) }
            else if face.squint > 0.5 || style == .happy { eye.translateBy(x: 0, y: 5); eye.stroke(curve(14, -21 * min(1, height)), with: color, style: StrokeStyle(lineWidth: 6, lineCap: .round)) }
            else {
                eye.scaleBy(x: 1, y: height)
                switch style {
                case .googly:
                    eye.fill(ellipse(38, 38), with: color)
                    eye.fill(ellipse(19, 19, x: pupil.x * 8, y: pupil.y * 8), with: .color(.black))
                    eye.fill(ellipse(6, 6, x: pupil.x * 8 + 4, y: pupil.y * 8 - 4), with: .color(.white))
                case .sleepy:
                    eye.fill(Path { $0.addArc(center: CGPoint(x: 0, y: -6), radius: 18, startAngle: .zero, endAngle: .degrees(180), clockwise: false); $0.closeSubpath() }, with: color)
                    eye.fill(ellipse(11, 11, x: pupil.x * 7, y: 2 + pupil.y * 2), with: .color(.black))
                case .cat:
                    eye.fill(Path { $0.move(to: CGPoint(x: -20, y: 0)); $0.addQuadCurve(to: CGPoint(x: 20, y: 0), control: CGPoint(x: 0, y: -30)); $0.addQuadCurve(to: CGPoint(x: -20, y: 0), control: CGPoint(x: 0, y: 30)) }, with: color)
                    eye.fill(ellipse(8, 20, x: pupil.x * 7), with: .color(.black))
                case .robot:
                    eye.fill(Path(roundedRect: CGRect(x: -17, y: -15, width: 34, height: 30), cornerRadius: 7), with: color)
                    eye.fill(Path(CGRect(x: -5 + pupil.x * 9, y: -6 + pupil.y * 6, width: 10, height: 12)), with: .color(.black))
                default: eye.fill(Path(roundedRect: CGRect(x: -9, y: -17, width: 18, height: 34), cornerRadius: 9), with: color)
                }
            }
            if prefs.voiceBrows {
                let raise = 27 + (side < 0 ? face.left : face.right) * 10, inner = face.worry * 7
                let brow = Path { $0.move(to: CGPoint(x: -side * 10, y: -raise - inner)); $0.addQuadCurve(to: CGPoint(x: side * 11, y: -raise + inner * 0.4), control: CGPoint(x: side * 2, y: -raise - inner * 0.5 - 6)) }
                var above = context
                above.translateBy(x: middle.x + side * 30, y: middle.y - 8)
                above.stroke(brow, with: color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            }
            if prefs.voiceBlush, face.blush > 0.02 { context.fill(ellipse(20, 11, x: middle.x + side * 52, y: middle.y + 18), with: .color(.pink.opacity(0.6 * min(1, face.blush)))) }
            if style == .cat {
                for slope in [-3.0, 3] { context.stroke(Path { $0.move(to: CGPoint(x: middle.x + side * 44, y: middle.y + 27 + slope)); $0.addLine(to: CGPoint(x: middle.x + side * 62, y: middle.y + 27 + slope * 2.4)) }, with: color, lineWidth: 1.5) }
            }
        }

        var mouth = context
        mouth.translateBy(x: middle.x, y: middle.y + 27)
        let kind = prefs.voiceMouth != .automatic ? prefs.voiceMouth : style == .cat ? .cat : style == .robot ? .bars : .smile
        switch kind {
        case .bars:
            for bar in -3...3 {
                let height = 4 + 20 * open * (0.35 + 0.65 * abs(sin(time * 11 + Double(bar) * 1.7)))
                mouth.fill(Path(roundedRect: CGRect(x: Double(bar) * 8 - 2.5, y: -height / 2 - face.smile * abs(Double(bar)) * 1.6 + 3, width: 5, height: height), cornerRadius: 2.5), with: color)
            }
        case .cat:
            if open > 0.08 { mouth.fill(ellipse(13, 15 * open, y: 4 + 7 * open), with: color) }
            for side in [-1.0, 1] { var half = mouth; half.translateBy(x: side * 8, y: 0); half.stroke(curve(8, 6 + 8 * face.smile), with: color, style: StrokeStyle(lineWidth: 4, lineCap: .round)) }
        case .smile:
            let bend = face.smile * 17, half = 15 + 3 * face.smile
            if open > 0.08 {
                let lips = Path { $0.move(to: CGPoint(x: -half, y: 0)); $0.addQuadCurve(to: CGPoint(x: half, y: 0), control: CGPoint(x: 0, y: bend * 0.4)); $0.addQuadCurve(to: CGPoint(x: -half, y: 0), control: CGPoint(x: 0, y: bend + 24 * open)) }
                mouth.fill(lips, with: color)
                mouth.stroke(lips, with: color, style: StrokeStyle(lineWidth: 3, lineJoin: .round))
            } else { mouth.stroke(curve(half, bend), with: color, style: line) }
        case .automatic, .none: break
        }
    }

    /// A picture can't change its expression, but it still leans and bobs. AppKit plays GIFs by itself.
    private struct Picture: NSViewRepresentable {
        let name: String
        func makeNSView(context: Context) -> NSImageView {
            let view = NSImageView()
            view.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
            return view
        }
        func updateNSView(_ view: NSImageView, context: Context) {
            guard view.identifier?.rawValue != name else { return }
            view.identifier = .init(name)
            view.image = NSImage(contentsOf: FaceImage.folder.appending(path: name))
        }
    }
}

struct CompanionSettings: View {
    @ObservedObject var prefs = Prefs.shared
    @StateObject private var shown = Shown()
    private final class Shown: ObservableObject { @Published var mood = Mood.resting }
    private let lips = Lips()
    var body: some View {
        Section {
            VStack(spacing: 10) {
                Companion(mood: shown.mood, lips: lips)
                Picker("Try an expression", selection: $shown.mood) { ForEach(Mood.allCases, id: \.self) { Text($0.rawValue.capitalized) } }.fixedSize()
            }
            .frame(maxWidth: .infinity).padding(.vertical, 6)
            Picker("Face", selection: $prefs.faceStyle) { ForEach(FaceLook.Style.allCases.filter { $0 != .image || !prefs.faceImage.isEmpty }, id: \.self) { Text($0.rawValue) } }
            if prefs.faceStyle != .image {
                ColorPicker("Colour", selection: Binding(get: { Color(nsColor: NSColor(hex: prefs.faceColor) ?? .white) }, set: { prefs.faceColor = NSColor($0).hex }), supportsOpacity: false)
                Picker("Mouth", selection: $prefs.voiceMouth) { ForEach(Companion.Mouth.allCases, id: \.self) { Text($0.rawValue) } }
                Toggle("Eyebrows", isOn: $prefs.voiceBrows)
                Toggle("Blush", isOn: $prefs.voiceBlush)
            }
            Picker("Expressions", selection: $prefs.voiceStrength) { ForEach(Companion.Strength.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented)
        } header: { Text("Its face") } footer: {
            Text("The face and colour are shared with the eyes beside the camera. Choose your own picture or GIF, and how it blinks, in Animation.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
