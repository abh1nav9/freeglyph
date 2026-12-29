import QuickLookThumbnailing
import SwiftUI

struct PanelTitle<Trailing: View>: View {
    let title: String, count: Int
    @ViewBuilder let trailing: Trailing
    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 14, weight: .semibold))
            if count > 0 { Text("\(count)").font(.system(size: 13)).foregroundStyle(Theme.dim) }
            Spacer()
            trailing
        }
        .frame(height: 28)
    }
}

/// The three-dot menu used beside a primary button.
struct MoreMenu<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        Menu { content } label: { Image(systemName: "ellipsis").frame(width: 28, height: 28).contentShape(Circle()) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).background(.white.opacity(0.12), in: Circle()).fixedSize().help("More").accessibilityLabel("More")
    }
}

final class Thumbnail: ObservableObject {
    @Published private(set) var image: NSImage?
    @MainActor func load(_ url: URL) async {
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 64, height: 64), scale: 2, representationTypes: .thumbnail)
        image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
    }
}

struct ShelfItem: View {
    let entry: ShelfEntry, shelf: Shelf
    @StateObject private var thumbnail = Thumbnail()
    @StateObject private var hover = Flag()
    var body: some View {
        VStack(spacing: 6) {
            Group {
                switch entry {
                case .file(let url): Image(nsImage: thumbnail.image ?? NSWorkspace.shared.icon(forFile: url.path)).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 6))
                case .link: Image(systemName: "link").font(.system(size: 26, weight: .light))
                case .text(let text): Text(text).font(.system(size: 9)).lineLimit(5).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .frame(width: 76, height: 56)
            Text(entry.name).font(.system(size: 11)).lineLimit(1).truncationMode(.middle).frame(width: 84)
        }
        .padding(8).background(.white.opacity(hover.on ? 0.14 : 0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if hover.on { CircleButton(label: "Remove \(entry.name)", symbol: "xmark", size: 18) { shelf.remove(entry) }.background(.black, in: Circle()).padding(3) }
        }
        .contentShape(Rectangle()).onHover { hover.on = $0 }
        .help("Drag it out, or double-click to open")
        .onTapGesture(count: 2) { if let url = entry.url { NSWorkspace.shared.open(url) } }
        .contextMenu {
            if let url = entry.image {
                Button("Convert to PNG") { shelf.convert { try Convert.image(url, to: .png) } }
                Button("Convert to JPEG") { shelf.convert { try Convert.image(url, to: .jpeg) } }
                Button("Convert to HEIC") { shelf.convert { try Convert.image(url, to: .heic) } }
                Button("Remove Background") { shelf.convert { try Convert.cutOut(url) } }
                Divider()
            }
            if case .file(let url) = entry { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
            Button("Remove") { shelf.remove(entry) }
        }
        .onDrag { entry.provider }
        .accessibilityElement(children: .combine).accessibilityAction(named: "Remove") { shelf.remove(entry) }
        .task { if case .file(let url) = entry { await thumbnail.load(url) } }
    }
}

struct DownloadItem: View {
    let item: Download
    var body: some View {
        VStack(spacing: 6) {
            ProgressRing(value: item.fraction).frame(width: 40, height: 40).overlay { Text("\(Int(item.fraction * 100))").font(.system(size: 11, weight: .semibold)).monospacedDigit() }.frame(width: 76, height: 56)
            Text("\(item.name), \(item.size)").font(.system(size: 11)).lineLimit(1).truncationMode(.middle).frame(width: 84)
        }
        .padding(8).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct ShelfView: View {
    @ObservedObject var shelf: Shelf
    @ObservedObject var downloads: Downloads
    @ObservedObject var prefs = Prefs.shared
    let dropping: Bool
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous), images = shelf.entries.compactMap(\.image), urls = shelf.entries.compactMap(\.url)
        VStack(spacing: 8) {
            PanelTitle(title: "Shelf", count: shelf.entries.count) {
                if !shelf.message.isEmpty { Text(shelf.message).font(.system(size: 11)).foregroundStyle(Theme.dim).lineLimit(1) }
                if !urls.isEmpty { ShareLink(items: urls) { Label("Share", systemImage: "square.and.arrow.up") }.buttonStyle(PillStyle()) }
                MoreMenu {
                    if !images.isEmpty { Button("Combine Images into PDF") { shelf.convert { try Convert.pdf(images) } } }
                    if !shelf.entries.isEmpty { Button("Clear Shelf", action: shelf.clear) }
                    Toggle("Add New Screenshots", isOn: $prefs.screenshots)
                    Toggle("Add Downloads", isOn: $prefs.downloads)
                }
                CircleButton(label: "Add files", symbol: "plus", size: 28, primary: true, action: shelf.choose)
            }
            Group {
                if shelf.entries.isEmpty, downloads.items.isEmpty {
                    EmptyState(symbol: "tray.and.arrow.down", title: dropping ? "Let go to keep it here" : "Drop files, links or text", detail: "Park them now, then drag them out wherever you need them.")
                } else {
                    ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { ForEach(downloads.items) { DownloadItem(item: $0) }; ForEach(shelf.entries, id: \.self) { ShelfItem(entry: $0, shelf: shelf) } }.padding(8) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            }
            .background(.white.opacity(dropping ? 0.14 : 0.04), in: shape)
            .overlay { shape.strokeBorder(.white.opacity(dropping ? 0.9 : 0.2), style: StrokeStyle(lineWidth: 1.5, dash: shelf.entries.isEmpty || dropping ? [6] : [])).allowsHitTesting(false) }
        }
        .onAppear(perform: shelf.prune)
    }
}

/// What the clipboard view lists: things you copied and snippets you saved.
enum ClipItem: Identifiable {
    case clip(Clip), snippet(Snippet)
    var id: UUID { switch self { case .clip(let clip): clip.id; case .snippet(let snippet): snippet.id } }
}

struct ClipboardView: View {
    @ObservedObject var state: AppState
    @ObservedObject var clipboard: Clipboard
    @ObservedObject var snippets: Snippets
    @ObservedObject var prefs = Prefs.shared
    @StateObject private var selection = Selection()
    @FocusState private var searching: Bool
    final class Selection: ObservableObject { @Published var index = 0; @Published var snippets = false }

    var body: some View {
        let readable = prefs.clipboard && !clipboard.blocked
        if !readable, snippets.list.isEmpty, !selection.snippets {
            if !prefs.clipboard {
                EmptyState(symbol: "doc.on.clipboard", title: "Clipboard history is off", detail: "Keeps the last \(Clipboard.limit) things you copy, until you quit.", button: ("Turn On", { prefs.clipboard = true }))
            } else {
                EmptyState(symbol: "hand.raised", title: "macOS is blocking clipboard access", detail: "Set FreeGlyph to Allow under Privacy & Security, Paste from Other Apps.",
                           button: ("Open System Settings", { openPrivacySettings("Pasteboard") }))
            }
        } else {
            let only = selection.snippets || !readable, saved = only || !state.query.isEmpty ? snippets.matching(state.query) : []
            let shown = (only ? [] : clipboard.matching(state.query).map(ClipItem.clip)) + saved.map(ClipItem.snippet)
            VStack(spacing: 8) {
                PanelTitle(title: only ? "Snippets" : "Clipboard", count: only ? snippets.list.count : clipboard.clips.count) {
                    if !prefs.pasteOnClick { hint("Click to copy") } else if Accessibility.allowed { hint("Click to paste") }
                    else { Button("Allow Pasting") { Accessibility.ask() }.buttonStyle(PillStyle()).help("Lets a click paste straight into the app you're using. Until then it copies.") }
                    search(shown)
                    if readable { CircleButton(label: only ? "Show the clipboard" : "Show snippets", symbol: only ? "doc.on.clipboard" : "curlybraces", size: 26) { selection.snippets.toggle(); selection.index = 0 } }
                    CircleButton(label: "Copy text from the screen", symbol: "text.viewfinder", size: 26, action: state.grabText)
                    if only { CircleButton(label: "Edit snippets", symbol: "plus", size: 26) { state.showSettings(.snippets) } }
                    else if !clipboard.clips.isEmpty { Button("Clear", action: clipboard.clear).buttonStyle(PillStyle()).help("Removes everything that isn't pinned") }
                }
                if !shown.isEmpty { cards(shown) }
                else if !state.query.isEmpty { EmptyState(symbol: "magnifyingglass", title: "No matches", detail: "Nothing here contains that.") }
                else if only { EmptyState(symbol: "curlybraces", title: "Save what you type often", detail: "Commands, code or replies, ready to paste.", button: ("New Snippet", { state.showSettings(.snippets) })) }
                else { EmptyState(symbol: "doc.on.clipboard", title: "Copy something", detail: "Text, images and files you copy show up here.\nPasswords from password managers are skipped.") }
            }
            .onChange(of: state.typing, initial: true) { if state.typing { searching = true } }
            .onChange(of: state.query) { selection.index = 0 }
        }
    }

    private func cards(_ shown: [ClipItem]) -> some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(shown) { item in
                        let selected = searching && shown.firstIndex { $0.id == item.id } == selection.index
                        switch item {
                        case .clip(let clip): ClipCard(clip: clip, clipboard: clipboard, selected: selected, use: { use(item) }, save: { snippets.list.insert(Snippet(text: $0), at: 0) })
                        case .snippet(let snippet): SnippetCard(snippet: snippet, selected: selected, use: { use(item) }, edit: { state.showSettings(.snippets) })
                        }
                    }
                }
            }
            .onChange(of: selection.index) { if shown.indices.contains(selection.index) { withAnimation(.easeOut(duration: 0.15)) { scroll.scrollTo(shown[selection.index].id) } } }
        }
    }

    private func hint(_ text: String) -> some View { Text(text).font(.system(size: 11)).foregroundStyle(Theme.dim) }

    private func search(_ shown: [ClipItem]) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Theme.dim).accessibilityHidden(true)
            TextField("Search", text: $state.query).textFieldStyle(.plain).font(.system(size: 12)).focused($searching)
                .onSubmit { if shown.indices.contains(selection.index) { use(shown[selection.index]) } }
                .onKeyPress(.leftArrow) { selection.index = max(0, selection.index - 1); return .handled }
                .onKeyPress(.rightArrow) { selection.index = max(0, min(shown.count - 1, selection.index + 1)); return .handled }
                .onKeyPress(.escape) { state.dismiss(); return .handled }
        }
        .padding(.horizontal, 10).frame(width: 150, height: 26)
        .background(.white.opacity(0.14), in: Capsule()).overlay { if searching { Capsule().strokeBorder(.white.opacity(0.5)) } }
    }

    /// Returns whether it only copied, so the card can say so.
    @discardableResult private func use(_ item: ClipItem) -> Bool {
        switch item {
        case .clip(let clip): guard clipboard.copy(clip) else { return false }
        case .snippet(let snippet): guard clipboard.copy(text: snippet.text) else { return false }
        }
        if prefs.pasteOnClick, Accessibility.allowed { state.paste(); return false }
        return true
    }
}

struct SnippetCard: View {
    let snippet: Snippet, selected: Bool, use: () -> Bool, edit: () -> Void
    @StateObject private var hover = Flag()
    @StateObject private var copied = Flag()
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button {
            copied.on = use()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied.on = false }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(snippet.text).font(.system(size: 11, design: .monospaced)).multilineTextAlignment(.leading).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                HStack(spacing: 4) {
                    Image(systemName: copied.on ? "checkmark" : "curlybraces")
                    Text(copied.on ? "Copied" : snippet.title).lineLimit(1)
                }
                .font(.system(size: 11, weight: .semibold))
            }
            .padding(10).frame(width: 180).frame(maxHeight: .infinity)
            .background(Theme.blue.opacity(hover.on || selected ? 0.4 : 0.25), in: shape)
            .overlay { if selected { shape.strokeBorder(.white.opacity(0.8), lineWidth: 1.5) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) { if hover.on { CircleButton(label: "Edit", symbol: "pencil", size: 20, action: edit).background(.black, in: Circle()).padding(5) } }
        .onHover { hover.on = $0 }
        .onDrag { NSItemProvider(object: snippet.text as NSString) }
        .accessibilityLabel("Snippet: \(snippet.title)").accessibilityAction(named: "Edit", edit)
    }
}

struct ClipCard: View {
    let clip: Clip, clipboard: Clipboard, selected: Bool, use: () -> Bool, save: (String) -> Void
    @StateObject private var hover = Flag()
    @StateObject private var copied = Flag()
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button { flash(use()) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Group {
                    if let image = clip.thumbnail { Image(nsImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 6)) }
                    else { Text(clip.preview).font(.system(size: 12)).multilineTextAlignment(.leading).foregroundStyle(clip.kind == .link ? AnyShapeStyle(Color(red: 0.6, green: 0.8, blue: 1)) : AnyShapeStyle(.white)) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: clip.thumbnail == nil ? .topLeading : .center)
                HStack(spacing: 4) {
                    Image(systemName: copied.on ? "checkmark" : clip.pinned ? "pin.fill" : symbol)
                    Text(copied.on ? "Copied" : clip.kind == .file ? clip.preview : time).lineLimit(1)
                }
                .font(.system(size: 10, weight: .medium)).foregroundStyle(copied.on || clip.pinned ? .white : Theme.dim)
            }
            .padding(10).frame(width: 140).frame(maxHeight: .infinity)
            .background(.white.opacity(hover.on || selected ? 0.16 : 0.08), in: shape)
            .overlay { if selected { shape.strokeBorder(.white.opacity(0.8), lineWidth: 1.5) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            if hover.on {
                HStack(spacing: 4) {
                    CircleButton(label: clip.pinned ? "Unpin" : "Pin", symbol: clip.pinned ? "pin.slash.fill" : "pin.fill", size: 20) { clipboard.togglePin(clip) }.background(.black, in: Circle())
                    CircleButton(label: "Delete", symbol: "xmark", size: 20) { clipboard.remove(clip) }.background(.black, in: Circle())
                }
                .padding(5)
            }
        }
        .onHover { hover.on = $0 }
        .contextMenu {
            Button("Copy") { flash(clipboard.copy(clip)) }
            Button(clip.pinned ? "Unpin" : "Pin") { clipboard.togglePin(clip) }
            if [.text, .link].contains(clip.kind) { Button("Save as Snippet") { if let text = clipboard.contents(clip).first?.string(forType: .string) { save(text) } } }
            Button("Delete") { clipboard.remove(clip) }
        }
        .onDrag {
            let provider = NSItemProvider()
            if let item = clipboard.contents(clip).first {
                for type in item.types { provider.registerDataRepresentation(forTypeIdentifier: type.rawValue, visibility: .all) { $0(item.data(forType: type), nil); return nil } }
            }
            return provider
        }
        .accessibilityLabel("\(clip.pinned ? "Pinned: " : "")\(clip.preview.prefix(80))")
        .accessibilityAction(named: clip.pinned ? "Unpin" : "Pin") { clipboard.togglePin(clip) }
        .accessibilityAction(named: "Delete") { clipboard.remove(clip) }
    }
    private func flash(_ on: Bool) {
        copied.on = on
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied.on = false }
    }
    private var time: String {
        Calendar.current.isDateInToday(clip.date) ? clip.date.formatted(date: .omitted, time: .shortened) : clip.date.formatted(.dateTime.day().month(.abbreviated))
    }
    private var symbol: String {
        switch clip.kind {
        case .text: "text.alignleft"
        case .link: "link"
        case .image: "photo"
        case .file: "doc"
        case .other: "questionmark.square"
        }
    }
}
