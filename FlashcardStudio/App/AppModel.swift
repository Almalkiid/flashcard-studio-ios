import SwiftUI

@MainActor @Observable
final class AppModel {
    private(set) var root = Deck(notes: [])
    private(set) var notes: [Note] = []
    private(set) var history: [LogEntry] = []
    private(set) var counts: [String: (new: Int, learning: Int, reviews: Int)] = [:]
    private(set) var stats: Statistics?
    private(set) var isLoading = true
    private(set) var isImporting = false
    var message: String?
    var settings: ReviewSettings { didSet { save(); recount() } }
    /// Whether ==highlighted== words are blanks to fill in, as well as {{these}}
    var highlights: Bool { didSet { UserDefaults.standard.set(highlights, forKey: "highlights"); reload() } }

    @ObservationIgnored let library = Library()
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// True from the start of a sitting until the notes are read again after it
    @ObservationIgnored private var isStale = false
    private(set) var isStudying = false

    var syntax: CardSyntax {
        var syntax = CardSyntax()
        syntax.clozePatterns = (highlights ? ["==[123;;]answer[;;hint]=="] : []) + ["{{[123;;]answer[;;hint]}}"]
        return syntax
    }

    init() {
        let saved = UserDefaults.standard
        var settings = ReviewSettings()
        if let value = saved.object(forKey: "newCards") as? Int { settings.limits.newCards = value }
        if let value = saved.object(forKey: "reviews") as? Int { settings.limits.reviews = value }
        if let value = saved.object(forKey: "retention") as? Double { settings.schedule.retention = min(max(value, 0.7), 0.97) }
        self.settings = settings
        highlights = saved.bool(forKey: "highlights")
        #if DEBUG && targetEnvironment(simulator)
        // For the screen tests: start with only the sample deck
        if CommandLine.arguments.contains("-sampleOnly") {
            try? FileManager.default.removeItem(at: library.decks)
            try? FileManager.default.removeItem(at: library.log)
            try? library.addSample()
        }
        #endif
        reload()
    }

    private func save() {
        UserDefaults.standard.set(settings.limits.newCards, forKey: "newCards")
        UserDefaults.standard.set(settings.limits.reviews, forKey: "reviews")
        UserDefaults.standard.set(settings.schedule.retention, forKey: "retention")
    }

    private static var now: Millis { (Date().timeIntervalSince1970 * 1000).rounded(.down) }

    /// Reads the notes again. While studying it waits for the end, so notes read half way through are never used.
    func reload() {
        guard !isStudying else { return }
        isStale = false
        let library = library, syntax = syntax, before = loading
        before?.cancel()
        loading = Task {
            // One reading at a time, and only the newest counts
            await before?.value
            guard !Task.isCancelled else { return }
            let now = Self.now
            let (contents, root, stats) = await Task.detached(priority: .userInitiated) {
                let contents = library.load(syntax), root = Deck(notes: contents.notes)
                return (contents, root, Statistics(cards: root.cards, history: contents.history, now: now))
            }.value
            guard !Task.isCancelled else { return }
            notes = contents.notes
            history = contents.history
            self.root = root
            self.stats = stats
            isLoading = false
            if !contents.problems.isEmpty { message = "Could not read: " + contents.problems.prefix(5).joined(separator: ", ") }
            recount()
        }
    }

    /// Starts a sitting, always from notes read after the last one ended. Nil when there is nothing to study.
    func begin(_ id: String) async -> (name: String, session: ReviewSession)? {
        guard !isStudying else { return nil }
        if isStale { reload() }
        while let task = loading {
            await task.value
            if task == loading { break }
        }
        func find(_ deck: Deck) -> Deck? { deck.id == id ? deck : deck.decks.lazy.compactMap(find).first }
        guard !isStudying, let deck = find(root) else { return nil }
        let session = ReviewSession(notes: deck.notes, settings: settings, history: history, storage: library)
        guard session.current != nil else { message = "Nothing to study in this deck right now."; return nil }
        isStudying = true
        isStale = true
        return (deck.name, session)
    }
    func endStudy() {
        isStudying = false
        reload()
    }

    /// Cards left out because of their two kinds of blanks
    var leftOut: Int { notes.reduce(0) { $0 + $1.questions.filter { !$0.isAskable }.count } }
    var setAside: [Card] { root.cards.filter(\.meta.suspended) }
    func bringBack(_ card: Card) {
        do { if try !library.bringBack(card) { message = "This card was changed in its note, so nothing was saved." } }
        catch { message = "Not saved: \(error.localizedDescription)" }
        reload()
    }

    private func recount() {
        let now = Self.now
        var counts: [String: (new: Int, learning: Int, reviews: Int)] = [:]
        func count(_ deck: Deck) {
            counts[deck.id] = ReviewSession.due(deck.cards, history: history, limits: settings.limits, learnAhead: settings.learnAhead, now: now)
            deck.decks.forEach(count)
        }
        count(root)
        self.counts = counts
    }

    func due(_ deck: Deck) -> Int { counts[deck.id].map { $0.new + $0.learning + $0.reviews } ?? 0 }

    func importFolder(_ folder: URL) {
        isImporting = true
        let library = library
        Task {
            let result = await Task.detached(priority: .userInitiated) { library.importFolder(folder) }.value
            isImporting = false
            var parts = [result.added == 1 ? "1 note copied." : "\(result.added) notes copied."]
            if result.kept > 0 { parts.append("\(result.kept) already here, left as they were.") }
            if !result.failed.isEmpty { parts.append("\(result.failed.count) could not be read: " + result.failed.prefix(3).joined(separator: ", ")) }
            if result.added + result.kept + result.failed.count == 0 { parts = ["There are no notes (.md files) in that folder."] }
            message = parts.joined(separator: " ")
            reload()
        }
    }

    func addSample() {
        do { try library.addSample() } catch { message = error.localizedDescription }
        reload()
    }

    /// Nil when saved, otherwise what went wrong.
    func addCard(front: String, back: String, deck: String) -> String? {
        do {
            guard try library.add(front: front, back: back, to: (deck.isEmpty ? "My cards" : deck) + "/New cards.md", syntax: syntax) else {
                return "This would not be read back as this card. Look for “::” in the text, a “#tag” at the start, a line with only “?”, or an unclosed code block."
            }
        } catch { return error.localizedDescription }
        reload()
        return nil
    }
}
