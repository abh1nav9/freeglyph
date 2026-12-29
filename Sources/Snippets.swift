import AppKit

/// Text you wrote or saved to use again: commands, code, replies.
struct Snippet: Codable, Identifiable, Equatable {
    var id = UUID(), name = "", text = ""
    var title: String { name.isEmpty ? String(text.prefix(40)) : name }
}

final class Snippets: ObservableObject {
    @Published var list: [Snippet] { didSet { if list != oldValue { save() } } }
    private let file: URL
    private var readable = true

    init(file: URL = .applicationSupportDirectory.appending(path: "FreeGlyph/Snippets.json")) {
        self.file = file
        list = []
        guard let data = try? Data(contentsOf: file) else { return }
        do { list = try JSONDecoder().decode([Snippet].self, from: data) } catch {
            readable = false // never write over a file that couldn't be understood
            NSLog("FreeGlyph: couldn't read the snippets: \(error.localizedDescription)")
        }
    }
    private func save() {
        guard readable else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
            try encoder.encode(list).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch { NSLog("FreeGlyph: couldn't save the snippets: \(error.localizedDescription)") }
    }
    func matching(_ query: String) -> [Snippet] {
        let words = query.split(separator: " ")
        return list.filter { snippet in !snippet.text.isEmpty && words.allSatisfy { snippet.name.localizedCaseInsensitiveContains($0) || snippet.text.localizedCaseInsensitiveContains($0) } }
    }
}
