import SwiftUI

/// Redraw rate for the seek bar: about one point of movement per step, and nothing at all while paused.
private func ticks(_ media: Media, fastest: Double) -> AnimationTimelineSchedule {
    .animation(minimumInterval: max(fastest, min(0.5, media.duration / 300)), paused: !media.playing && media.scrub == nil)
}

struct CircleButton: View {
    let label: String, symbol: String
    var size: CGFloat = 30
    var primary = false
    let action: () -> Void
    @StateObject private var hover = Flag()
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size * 0.42)).frame(width: size, height: size)
                .foregroundStyle(primary ? .black : .white).background(.white.opacity(primary ? 1 : hover.on ? 0.24 : 0.12), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain).onHover { hover.on = $0 }.help(label).accessibilityLabel(label)
    }
}

/// The seek bar. The dot marks the current moment; pointing at the bar enlarges both and shows the time under the pointer.
struct Scrubber: View {
    final class Pointer: ObservableObject { @Published var x: Double? }
    @ObservedObject var media: Media
    let position: Double
    @StateObject private var pointer = Pointer()

    var body: some View {
        GeometryReader { area in
            let width = area.size.width, active = pointer.x != nil || media.scrub != nil
            let dot = width * min(1, max(0, position / media.duration))
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2)).frame(height: active ? 7 : 4)
                Capsule().fill(.tint).frame(width: dot, height: active ? 7 : 4)
                Circle().fill(.white).frame(width: 10, height: 10).shadow(color: .black.opacity(0.4), radius: 2, y: 1)
                    .scaleEffect(active ? 1.6 : 1).offset(x: dot - 5)
                if let x = media.scrub.map({ $0 / media.duration * width }) ?? pointer.x {
                    Text(clock(x / width * media.duration)).font(.system(size: 11, weight: .semibold)).foregroundStyle(.black)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(.white, in: Capsule())
                        .fixedSize().frame(width: 60).offset(x: min(width - 30, max(30, x)) - 30, y: -20)
                }
            }
            .frame(maxHeight: .infinity).contentShape(Rectangle())
            .animation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .spring(duration: 0.25, bounce: 0.3), value: active)
            .onContinuousHover { phase in
                if case .active(let point) = phase { pointer.x = min(width, max(0, point.x)) } else { pointer.x = nil }
            }
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { media.scrub = min(1, max(0, $0.location.x / width)) * media.duration }
                .onEnded { _ in
                    if let target = media.scrub { media.seek(to: target) }
                    media.scrub = nil
                })
        }
        .frame(height: 20)
        .accessibilityElement().accessibilityLabel("Playback position").accessibilityValue(clock(position))
        .accessibilityAdjustableAction { media.seek(to: min(media.duration, max(0, position + ($0 == .increment ? 10 : -10)))) }
    }
}

struct MusicCard: View {
    @ObservedObject var media: Media
    var back: (() -> Void)?
    var lyrics: (() -> Void)?

    init(media: Media, back: (() -> Void)? = nil, lyrics: (() -> Void)? = nil) {
        self.media = media
        self.back = back
        self.lyrics = lyrics
    }

    var body: some View {
        if media.listing, lyrics != nil {
            PlayerList(media: media)
        } else if media.title.isEmpty {
            EmptyState(symbol: "music.note", title: "Nothing playing", detail: "Play something in any app\nand it shows up here.")
        } else {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Artwork(image: media.art, size: 72).shadow(color: Color(nsColor: media.tint ?? .clear).opacity(0.45), radius: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            if let back { Button { back() } label: { Label("Back", systemImage: "chevron.left") }.buttonStyle(PillStyle()) }
                            if let lyrics {
                                if media.players.count > 1 { PlayerSwitch(media: media) } else if let app = media.app { AppIcon(app: app, size: 18) }
                                Spacer()
                                IconButton(label: "Lyrics", symbol: "quote.bubble", size: 12, inset: 11, action: lyrics)
                                if let playerURL { IconButton(label: "Open player", symbol: "arrow.up.forward.square", size: 12, inset: 11) { NSWorkspace.shared.open(playerURL) } }
                            }
                        }
                        Text(media.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        Text(media.artist).font(.system(size: 12)).foregroundStyle(Theme.dim).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Spacer(minLength: 2)
                if media.duration > 0 {
                    TimelineView(ticks(media, fastest: 0.1)) { _ in
                        let position = media.scrub ?? media.position
                        VStack(spacing: 0) {
                            HStack { Text(clock(position)); Spacer(); Text("-" + clock(media.duration - position)) }
                                .font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.dim).accessibilityHidden(true)
                            Scrubber(media: media, position: position).allowsHitTesting(media.controllable)
                        }
                    }
                }
                Spacer(minLength: 2)
                HStack(spacing: 12) {
                    CircleButton(label: "Previous", symbol: "backward.fill", action: media.previous)
                    CircleButton(label: media.playing ? "Pause" : "Play", symbol: media.playing ? "pause.fill" : "play.fill", size: 38, primary: true, action: media.togglePlay)
                    CircleButton(label: "Next", symbol: "forward.fill", action: media.next)
                }
                .disabled(!media.controllable).opacity(media.controllable ? 1 : 0.35)
                .help(media.controllable ? "" : "macOS only lets FreeGlyph control the app that played last. Use the app itself.")
            }
        }
    }
    private var playerURL: URL? { media.app.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) } }
}

struct AppIcon: View {
    let app: String, size: CGFloat
    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: size, height: size).accessibilityHidden(true)
        } else { Image(systemName: "music.note").font(.system(size: size * 0.6)).frame(width: size, height: size).accessibilityHidden(true) }
    }
}

/// Shows that several apps have something to play, and opens the list.
struct PlayerSwitch: View {
    @ObservedObject var media: Media
    @ObservedObject var prefs = Prefs.shared
    var body: some View {
        Button { media.listing = true } label: {
            HStack(spacing: 4) {
                if let app = media.app { AppIcon(app: app, size: 16) }
                if prefs.player == media.app { Image(systemName: "pin.fill").font(.system(size: 9)) }
                Text("\(media.players.count)").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .padding(.leading, 3).padding(.trailing, 8).frame(height: 22).background(.white.opacity(0.14), in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain).help("Choose which app to show").accessibilityLabel("\(media.players.count) apps have media. Choose which to show")
    }
}

/// Every app with something to play. Choosing one pins it; choosing it again goes back to whatever is playing.
struct PlayerList: View {
    @ObservedObject var media: Media
    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Playing").font(.system(size: 13, weight: .semibold))
                Text("Click to pin").font(.system(size: 11)).foregroundStyle(Theme.dim)
                Spacer()
                CircleButton(label: "Close list", symbol: "xmark", size: 22) { media.listing = false }
            }
            ScrollView(showsIndicators: false) { VStack(spacing: 5) { ForEach(media.players) { PlayerRow(player: $0, media: media) } } }
        }
    }
}

struct PlayerRow: View {
    let player: Player, media: Media
    @ObservedObject var prefs = Prefs.shared
    @StateObject private var hover = Flag()
    var body: some View {
        let pinned = prefs.player == player.app
        HStack(spacing: 8) {
            Button { media.pin(pinned ? "" : player.app) } label: {
                HStack(spacing: 9) {
                    AppIcon(app: player.app, size: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(player.title).font(.system(size: 12, weight: .semibold))
                        Text(player.artist.isEmpty ? player.name : player.artist).font(.system(size: 11)).foregroundStyle(Theme.dim)
                    }
                    .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    if pinned || hover.on { Image(systemName: pinned ? "pin.fill" : "pin").font(.system(size: 11)).foregroundStyle(pinned ? .white : Theme.dim) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(pinned ? "Unpin" : "Pin \(player.name)").accessibilityLabel("\(player.name), \(player.title)").accessibilityAddTraits(pinned ? .isSelected : [])
            if player.controllable {
                CircleButton(label: player.playing ? "Pause \(player.name)" : "Play \(player.name)", symbol: player.playing ? "pause.fill" : "play.fill", size: 26) { media.togglePlay(player) }
            } else if player.playing { PlayingBars(color: .white).frame(width: 18, height: 14).padding(.horizontal, 4).help("macOS only lets FreeGlyph control the app that played last") }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(.white.opacity(pinned ? 0.2 : hover.on ? 0.14 : 0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .onHover { hover.on = $0 }
    }
}

/// Music on its own: the player beside lyrics that light up as they're sung.
struct LyricsView: View {
    @ObservedObject var media: Media
    let back: () -> Void
    @ObservedObject var prefs = Prefs.shared
    var body: some View {
        let tint = Color(nsColor: media.tint ?? .gray)
        HStack(spacing: 24) {
            MusicCard(media: media, back: back).frame(width: 250)
            Group {
                if !media.lyrics.isEmpty { LyricLines(media: media) }
                else if !prefs.lyrics { EmptyState(symbol: "quote.bubble", title: "Lyrics are off", detail: "Song details go to lrclib.net to find them.", button: ("Turn On", { prefs.lyrics = true })) }
                else { EmptyState(symbol: "quote.bubble", title: "No synced lyrics", detail: "None found for this song.") }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.14)) }
        .task(id: "\(prefs.lyrics)\(media.trackKey)") { await media.loadLyrics(enabled: prefs.lyrics) }
    }
}

struct LyricLines: View {
    @ObservedObject var media: Media
    var body: some View {
        TimelineView(ticks(media, fastest: 0.25)) { _ in
            let current = media.lyrics.lastIndex { $0.time <= (media.scrub ?? media.position) } ?? 0
            ScrollViewReader { scroll in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(media.lyrics.indices, id: \.self) { index in line(index, current: index == current).id(index) }
                    }
                    .padding(.vertical, 60)
                }
                .onChange(of: current, initial: true) { withAnimation(.easeInOut(duration: 0.35)) { scroll.scrollTo(current, anchor: .center) } }
            }
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.25), .init(color: .black, location: 0.75), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
    }

    private func line(_ index: Int, current: Bool) -> some View {
        let lyric = media.lyrics[index], text = lyric.text.isEmpty ? "♪" : lyric.text
        return Button { media.seek(to: lyric.time) } label: {
            Group {
                if current {
                    TimelineView(ticks(media, fastest: 0.08)) { _ in
                        Text(sung(text, sungCharacters(in: text, start: lyric.time, next: media.lyrics.dropFirst(index + 1).first?.time, at: media.scrub ?? media.position)))
                    }
                } else { Text(text).foregroundStyle(.white.opacity(0.4)).blur(radius: 0.8) }
            }
            .font(.system(size: 18, weight: .bold)).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Jump to this line")
    }
    private func sung(_ text: String, _ count: Int) -> AttributedString {
        var done = AttributedString(String(text.prefix(count))), rest = AttributedString(String(text.dropFirst(count)))
        done.foregroundColor = .white
        rest.foregroundColor = .white.opacity(0.45)
        return done + rest
    }
}
