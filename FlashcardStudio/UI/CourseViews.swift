import SwiftUI

/// How much of a course or unit has been started.
struct ProgressLine: View {
    let progress: Progress
    var height: CGFloat = 10
    var ink = LinearGradient(colors: [Palette.main], startPoint: .leading, endPoint: .trailing)

    var body: some View {
        GeometryReader { geo in
            Capsule().fill(Palette.track)
                .overlay(alignment: .leading) {
                    // A first card already shows
                    if progress.started > 0 { Capsule().fill(ink).frame(width: max(height, geo.size.width * progress.share)) }
                }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// "20 new · 3 learning · 15 to review", in the colours of the answer buttons.
struct DueLine: View {
    let counts: (new: Int, learning: Int, reviews: Int)

    var body: some View {
        let parts = [(counts.new, "new", Palette.blueInk), (counts.learning, "learning", Palette.orangeInk), (counts.reviews, "to review", Palette.greenInk)].filter { $0.0 > 0 }
        if parts.isEmpty {
            Label("Done for today", systemImage: "checkmark.circle.fill").foregroundStyle(Palette.greenInk)
        } else {
            parts.enumerated().reduce(Text("")) { line, part in
                line + Text(part.offset == 0 ? "" : "  ·  ").foregroundColor(Palette.muted) + Text("\(part.element.0) \(part.element.1)").foregroundColor(part.element.2)
            }
        }
    }
}

/// Which courses are on the first screen.
struct ChooseCoursesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String> = []

    var body: some View {
        List {
            Section {
                ForEach(model.courses) { course in
                    let on = picked.contains(course.id)
                    Button { if on { picked.remove(course.id) } else { picked.insert(course.id) } } label: {
                        HStack(spacing: 12) {
                            Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(on ? Palette.main : Palette.muted)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(course.title).font(.headline).foregroundStyle(Palette.text)
                                Text("\(model.progress[course.id]?.total ?? 0) cards").font(.subheadline).foregroundStyle(Palette.muted)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            } header: { Text("Which ones are you studying?") } footer: { Text("Only these are on the first screen. The others stay on your phone, and you can change this at any time.") }
        }
        .navigationTitle("Your courses").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { model.chosen = picked; dismiss() }.disabled(picked.isEmpty)
            }
        }
        .onAppear { picked = (model.chosen ?? []).intersection(model.courses.map(\.id)) }
        .interactiveDismissDisabled(model.chosen == nil)
    }
}

/// One course: its exam date, its weak cards and its units.
struct CourseView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let course: Course
    /// Starts a deck, or practice, once this page is closed
    let start: (String, Bool) -> Void
    @State private var hasExam: Bool
    @State private var exam: Date

    init(course: Course, exam: Date?, start: @escaping (String, Bool) -> Void) {
        self.course = course
        self.start = start
        let coming = exam.flatMap { $0 > .now ? $0 : nil }
        _hasExam = State(initialValue: coming != nil)
        _exam = State(initialValue: coming ?? Calendar.current.date(byAdding: .month, value: 1, to: .now) ?? .now)
    }

    var body: some View {
        let weak = model.weak[course.id]?.count ?? 0
        List {
            Section {
                Toggle("Exam date", isOn: $hasExam.animation())
                if hasExam {
                    DatePicker("Exam", selection: $exam, in: (Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now)..., displayedComponents: .date)
                }
            } footer: { Text(pace) }
            if weak > 0 {
                Section {
                    Button { start(course.id, true) } label: {
                        Label(weak == 1 ? "Practise 1 weak card" : "Practise \(weak) weak cards", systemImage: "arrow.clockwise")
                            .font(.headline).foregroundStyle(Palette.orangeInk).frame(minHeight: 36)
                    }
                } footer: { Text("The cards you forgot in the last two weeks, or often. This is extra practice: it does not change when they come back.") }
            }
            if !course.deck.decks.isEmpty {
                Section("Units") { ForEach(course.deck.decks) { unit($0) } }
            }
        }
        .navigationTitle(course.title).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .onChange(of: hasExam) { save() }
        .onChange(of: exam) { save() }
    }

    private func save() { model.setExam(hasExam ? exam : nil, for: course) }

    private var pace: String {
        guard hasExam else { return "Set it, and the app works out how many new cards you need each day." }
        guard let pace = model.paces[course.id] else { return "" }
        guard pace.newCards > 0 else { return "You have started every card. Now there are only reviews." }
        let last = Day.start(pace.lastNewDay).map { Date(timeIntervalSince1970: $0 / 1000).formatted(.dateTime.day().month(.wide)) } ?? ""
        return "\(pace.newCards) new cards a day until \(last)" + (pace.daysLeft > 14 ? ", then a week of reviews only." : ".")
            + " Reviews come on top of that."
    }

    private func unit(_ deck: Deck) -> some View {
        let progress = model.progress[deck.id] ?? Progress([])
        return Button { start(deck.id, false) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(deck.name).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Text("\(progress.started)/\(progress.total)").font(.caption.monospacedDigit()).foregroundStyle(Palette.muted)
                }
                ProgressLine(progress: progress, height: 6)
            }
            .padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(deck.name), \(progress.started) of \(progress.total) cards started")
    }
}
