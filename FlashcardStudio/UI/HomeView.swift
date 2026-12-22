import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.book) private var book
    @State private var study: Study?
    @State private var sheet: Sheet?
    @State private var importing = false
    /// What to start once the sheet has gone
    @State private var next: (id: String, practising: Bool)?

    struct Study: Identifiable { let id = UUID(); let name: String; let model: StudyModel }
    enum Sheet: Identifiable {
        case add, stats, settings, choose, course(Course)
        var id: String {
            switch self {
            case .add: "add"
            case .stats: "stats"
            case .settings: "settings"
            case .choose: "choose"
            case .course(let course): course.id
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            bar
            if model.isLoading { ProgressView("Reading your cards…").frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if model.root.notes.isEmpty { empty }
            else { courses }
        }
        .background(Palette.bg.ignoresSafeArea())
        .overlay {
            if let at = model.importing {
                ProgressView(at.isEmpty ? "Copying your notes…" : "Copying your notes… \(at)").padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .fullScreenCover(item: $study, onDismiss: model.endStudy) { study in
            BookReader { _ in StudyView(name: study.name, model: study.model) }.fontDesign(.rounded).tint(Palette.main)
        }
        .sheet(item: $sheet, onDismiss: afterSheet) { sheet in
            NavigationStack {
                switch sheet {
                case .add: AddCardView(decks: names(model.root))
                case .stats: StatsView()
                case .settings: SettingsView()
                case .choose: ChooseCoursesView()
                case .course(let course): CourseView(course: course, exam: model.exam(of: course)) { next = ($0, $1); self.sheet = nil }
                }
            }
            .fontDesign(.rounded).tint(Palette.main)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let folder): model.bringIn([folder])
            case .failure(let error): model.message = error.localizedDescription
            }
        }
        .alert("Flashcard Studio", isPresented: Binding { model.message != nil } set: { if !$0 { model.message = nil } }) {
            Button("OK") {}
        } message: { Text(model.message ?? "") }
        .onChange(of: model.courses.count, initial: true) { offerChoice() }
        .onChange(of: model.message) { offerChoice() }
    }

    /// The first time there are several courses, the ones being studied are asked for.
    private func offerChoice() {
        guard model.chosen == nil, model.courses.count > 2, sheet == nil, study == nil, model.message == nil, model.importing == nil else { return }
        sheet = .choose
    }
    private func afterSheet() {
        guard let (id, practising) = next else { return }
        next = nil
        begin(id, practising)
    }

    private func names(_ deck: Deck) -> [String] { (deck.id.isEmpty ? [] : [deck.id]) + deck.decks.flatMap(names) }

    private var bar: some View {
        HStack(spacing: 4) {
            Text("My courses").heading(26).foregroundStyle(Palette.text).lineLimit(1).minimumScaleFactor(0.5)
            Spacer()
            icon("chart.bar.fill", "Statistics") { sheet = .stats }
            icon("gearshape.fill", "Settings") { sheet = .settings }
            Menu {
                Button("Update cards", systemImage: "arrow.down.circle") { if !model.update() { importing = true } }
                Button("Add a folder", systemImage: "folder.badge.plus") { importing = true }
                Button("New card", systemImage: "plus") { sheet = .add }
                Button("Choose courses", systemImage: "checklist") { sheet = .choose }
            } label: { Image(systemName: "ellipsis.circle.fill").font(.system(size: 19, weight: .semibold)).foregroundStyle(Palette.main).frame(width: 44, height: 44) }
                .accessibilityLabel("More")
        }
        .padding(.horizontal, 18).padding(.vertical, 6)
    }

    private func icon(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(Palette.main).frame(width: 44, height: 44)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }

    private var empty: some View {
        ScrollView {
            VStack(spacing: 14) {
                Image(systemName: "rectangle.on.rectangle.angled").font(.system(size: 52)).foregroundStyle(Palette.main).accessibilityHidden(true)
                Text("Add your cards").heading(24).foregroundStyle(Palette.text)
                Text("Pick a folder of notes, such as one from Obsidian. The app works on its own copy, so your notes there are not changed.")
                    .multilineTextAlignment(.center).foregroundStyle(Palette.muted)
                Button("Pick a folder") { importing = true }.buttonStyle(.main)
                Button("Try the sample deck") { model.addSample() }.buttonStyle(.soft)
            }
            .padding(24).frame(maxWidth: 460).frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
    }

    private var courses: some View {
        let mine = model.myCourses, first = mine.first
        let canStart = first.map { model.due($0.deck) > 0 } ?? false
        return Pages(side: canStart ? SideAction(symbol: "play.fill", label: "Start") { begin(first!.id) } : nil) {
            if let first { lead(first) }
        } right: {
            if mine.count > 1 {
                Text("Other courses").topicLine()
                ForEach(mine.dropFirst()) { row($0) }
            }
        } actions: {
            if canStart { Button("Start") { begin(first!.id) }.buttonStyle(.main) }
        }
    }

    private func dueCounts(_ course: Course) -> (new: Int, learning: Int, reviews: Int) { model.counts[course.id] ?? (0, 0, 0) }
    private func started(_ progress: Progress) -> String { "\(progress.started.formatted()) of \(progress.total.formatted()) cards started" }

    /// The course studied last: a tap starts it.
    private func lead(_ course: Course) -> some View {
        let progress = model.progress[course.id] ?? Progress([])
        return VStack(alignment: .leading, spacing: 14) {
            Button { begin(course.id) } label: {
                VStack(alignment: .leading, spacing: 14) {
                    Text(course.title).heading(30).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                    ProgressLine(progress: progress, height: 12)
                    Text(started(progress)).font(.subheadline).foregroundStyle(Palette.muted)
                    DueLine(counts: dueCounts(course)).font(.headline)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityIdentifier("lead course")
            if let pace = model.paces[course.id] {
                Label(pace.daysLeft == 1 ? "Exam tomorrow" : "Exam in \(pace.daysLeft) days", systemImage: "calendar").font(.subheadline).foregroundStyle(Palette.violetInk)
            }
            if let stats = model.stats, stats.streak > 0 {
                Label("\(stats.streak)-day streak · \(stats.today) answered today", systemImage: "flame.fill").font(.subheadline).foregroundStyle(Palette.orangeInk)
            }
            Button("Units and exam date") { sheet = .course(course) }.buttonStyle(.soft)
        }
        .cardStyle()
    }

    private func row(_ course: Course) -> some View {
        let progress = model.progress[course.id] ?? Progress([])
        return HStack(spacing: 4) {
            Button { begin(course.id) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    Text(course.title).font(.headline).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                    ProgressLine(progress: progress, height: 6)
                    DueLine(counts: dueCounts(course)).font(.subheadline)
                }
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            Button { sheet = .course(course) } label: {
                Image(systemName: "list.bullet").font(.headline).foregroundStyle(Palette.main).frame(width: 44, height: 48)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Units and exam date of \(course.title)")
        }
        .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 12)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.edge, lineWidth: 1.5))
    }

    private func begin(_ id: String, _ practising: Bool = false) {
        Task {
            guard let (name, session) = await model.begin(id, practising: practising) else { return }
            // Something else was opened in the meantime, so the cards could not come up
            guard sheet == nil, !importing, model.message == nil else { return model.endStudy() }
            study = Study(name: name, model: StudyModel(session))
        }
    }
}
