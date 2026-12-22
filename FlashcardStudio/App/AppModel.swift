import SwiftUI

@MainActor @Observable
final class AppModel {
    private(set) var root = Deck(notes: [])
    private(set) var notes: [Note] = []
    private(set) var history: [LogEntry] = []
    private(set) var counts: [String: (new: Int, learning: Int, reviews: Int)] = [:]
    private(set) var stats: Statistics?
    private(set) var isLoading = true
    /// What is being copied in, such as "34 of 139"; nil when nothing is
    private(set) var importing: String?
    private(set) var courses: [Course] = []
    private(set) var progress: [String: Progress] = [:]
    private(set) var weak: [String: [Card]] = [:]
    private(set) var paces: [String: ExamPace] = [:]
    /// The courses being studied, by id; nil until they are chosen
    var chosen: Set<String>? { didSet { UserDefaults.standard.set(chosen.map(Array.init), forKey: "courses") } }
    /// Exam days, as YYYY-MM-DD, by course
    private(set) var exams: [String: String] { didSet { UserDefaults.standard.set(exams, forKey: "exams") } }
    private var lastCourse: String? { didSet { UserDefaults.standard.set(lastCourse, forKey: "lastCourse") } }
    var newInOrder: Bool { didSet { UserDefaults.standard.set(newInOrder, forKey: "newInOrder"); settings.newInOrder = newInOrder } }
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
        let inOrder = saved.object(forKey: "newInOrder") as? Bool ?? true
        newInOrder = inOrder
        settings.newInOrder = inOrder
        chosen = (saved.array(forKey: "courses") as? [String]).map(Set.init)
        exams = saved.dictionary(forKey: "exams") as? [String: String] ?? [:]
        lastCourse = saved.string(forKey: "lastCourse")
        self.settings = settings
        highlights = saved.bool(forKey: "highlights")
        #if DEBUG && targetEnvironment(simulator)
        // For the screen tests: start with only the sample deck
        if CommandLine.arguments.contains("-sampleOnly") {
            try? FileManager.default.removeItem(at: library.decks)
            try? FileManager.default.removeItem(at: library.log)
            try? library.addSample()
            chosen = nil
            exams = [:]
            lastCourse = nil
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
            let known = Set(courses.map(\.id)), found = Course.all(in: root)
            // A course that was added now is shown at once
            if !isLoading, let mine = chosen { chosen = mine.union(found.map(\.id).filter { !known.contains($0) }) }
            courses = found
            self.stats = stats
            isLoading = false
            if !contents.problems.isEmpty { message = "Could not read: " + contents.problems.prefix(5).joined(separator: ", ") }
            recount()
        }
    }

    /// Starts a sitting, always from notes read after the last one ended. Nil when there is nothing to study.
    func begin(_ id: String, practising: Bool = false) async -> (name: String, session: ReviewSession)? {
        guard !isStudying else { return nil }
        if isStale { reload() }
        while let task = loading {
            await task.value
            if task == loading { break }
        }
        func find(_ deck: Deck) -> Deck? { deck.id == id ? deck : deck.decks.lazy.compactMap(find).first }
        guard !isStudying, let deck = find(root) else { return nil }
        let course = course(of: id), rules = course.map(settings(for:)) ?? settings
        let session = practising ? ReviewSession(practising: Weak.cards(deck.cards, history: history, now: Self.now), notes: deck.notes, settings: rules, storage: library)
            : ReviewSession(notes: deck.notes, settings: rules, history: course.map(history(of:)) ?? history, storage: library)
        guard session.current != nil else {
            let hasNew = deck.cards.contains { $0.schedule == nil && ReviewSession.isAvailable($0, Self.now) }
            message = practising ? "No weak cards right now."
                : hasNew ? "You have done today's new cards. For more, change the number of new cards in Settings, or the exam date of the course."
                : "Nothing to study here right now."
            return nil
        }
        if let course { lastCourse = course.id }
        isStudying = true
        isStale = true
        return (course?.id == id ? course!.title : deck.name, session)
    }

    // MARK: Courses

    private func course(of id: String) -> Course? { courses.first { $0.holds(id) } }
    private func history(of course: Course) -> [LogEntry] { history.filter { course.holds($0.dk) } }

    /// The daily limits of a course: with an exam date, the pace that finishes it in time.
    private func settings(for course: Course) -> ReviewSettings {
        var settings = settings
        if let pace = paces[course.id] {
            settings.limits.newCards = pace.newCards
            // More new cards a day bring more reviews, and those must not pile up before the exam
            settings.limits.reviews = max(settings.limits.reviews, pace.newCards * 10)
        }
        return settings
    }

    func setExam(_ day: Date?, for course: Course) {
        exams[course.id] = day.map { Day.of(($0.timeIntervalSince1970 * 1000).rounded()) }
        recount()
    }
    func exam(of course: Course) -> Date? { exams[course.id].flatMap(Day.start).map { Date(timeIntervalSince1970: $0 / 1000) } }

    /// The courses being studied, the one studied last first.
    var myCourses: [Course] {
        let picked = courses.filter { chosen?.contains($0.id) ?? true }
        // The chosen ones can all be gone from the folders; the screen must not be empty then
        let mine = picked.isEmpty ? courses : picked
        return mine.filter { $0.id == lastCourse } + mine.filter { $0.id != lastCourse }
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
        let now = Self.now, today = Day.of(now), start = Day.start(today) ?? now
        var counts: [String: (new: Int, learning: Int, reviews: Int)] = [:], progress: [String: Progress] = [:], paces: [String: ExamPace] = [:]
        for course in courses {
            guard let exam = exams[course.id] else { continue }
            let new = course.deck.cards.filter { $0.schedule.map { $0.state == .new } ?? true && !$0.meta.suspended }.count
            let begun = history(of: course).filter { $0.t >= start && $0.isNew }.count
            paces[course.id] = ExamPace(exam: exam, new: new, startedToday: begun, today: today)
        }
        self.paces = paces
        for course in courses {
            let limits = settings(for: course).limits, history = history(of: course)
            func count(_ deck: Deck) {
                counts[deck.id] = ReviewSession.due(deck.cards, history: history, limits: limits, learnAhead: settings.learnAhead, now: now)
                progress[deck.id] = Progress(deck.cards)
                deck.decks.forEach(count)
            }
            count(course.deck)
            weak[course.id] = Weak.cards(course.deck.cards, history: history, now: now)
        }
        self.counts = counts
        self.progress = progress
    }

    func due(_ deck: Deck) -> Int { counts[deck.id].map { $0.new + $0.learning + $0.reviews } ?? 0 }

    /// Reads the folders again that were copied in before. False when there are none, so one has to be picked.
    func update() -> Bool {
        let folders = library.foldersToUpdate()
        guard !folders.isEmpty else { return false }
        bringIn(folders)
        return true
    }

    func bringIn(_ folders: [URL]) {
        guard importing == nil, !isStudying else { return }
        importing = ""
        let library = library, syntax = syntax, now = Self.now
        // Leaving the app must not stop it half way
        let task = UIApplication.shared.beginBackgroundTask()
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                folders.reduce(into: Library.Imported()) { all, folder in
                    let one = library.importFolder(folder, syntax, now: now) { at, count in Task { @MainActor in if self.importing != nil { self.importing = "\(at) of \(count)" } } }
                    all.notes += one.notes; all.changed += one.changed; all.same += one.same
                    all.added += one.added; all.removed += one.removed; all.failed += one.failed
                }
            }.value
            importing = nil
            UIApplication.shared.endBackgroundTask(task)
            var parts: [String] = []
            if result.notes > 0 { parts.append(result.notes == 1 ? "1 new note." : "\(result.notes) new notes.") }
            if result.changed > 0 {
                parts.append((result.changed == 1 ? "1 note updated" : "\(result.changed) notes updated") + ": \(result.added) \(result.added == 1 ? "card" : "cards") added, \(result.removed) removed. Your progress on the other cards is kept.")
            }
            if parts.isEmpty, result.failed.isEmpty { parts.append("Your cards are up to date.") }
            if !result.failed.isEmpty { parts.append("\(result.failed.count) could not be read: " + result.failed.prefix(3).joined(separator: ", ")) }
            if result.notes + result.changed + result.same + result.failed.count == 0 { parts = ["There are no notes (.md files) in that folder."] }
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
