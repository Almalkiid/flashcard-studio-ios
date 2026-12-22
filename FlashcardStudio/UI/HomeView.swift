import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.book) private var book
    @State private var study: Study?
    @State private var sheet: Sheet?
    @State private var importing = false
    @State private var open: Set<String> = []

    struct Study: Identifiable { let id = UUID(); let name: String; let model: StudyModel }
    enum Sheet: String, Identifiable { case add, stats, settings; var id: String { rawValue } }

    /// A folder that only holds one other folder is passed over, so the list starts where there is a choice.
    private var top: Deck {
        var deck = model.root
        while deck.decks.count == 1, deck.notes.count == deck.decks[0].notes.count, !deck.decks[0].decks.isEmpty { deck = deck.decks[0] }
        return deck
    }

    var body: some View {
        VStack(spacing: 0) {
            bar
            if model.isLoading { ProgressView("Reading your cards…").frame(maxWidth: .infinity, maxHeight: .infinity) }
            else if model.root.notes.isEmpty { empty }
            else { decks }
        }
        .background(Palette.bg.ignoresSafeArea())
        .overlay {
            if model.isImporting {
                ProgressView("Copying your notes…").padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .fullScreenCover(item: $study, onDismiss: model.endStudy) { study in
            BookReader { _ in StudyView(name: study.name, model: study.model) }.fontDesign(.rounded).tint(Palette.main)
        }
        .sheet(item: $sheet) { sheet in
            NavigationStack {
                switch sheet {
                case .add: AddCardView(decks: names(model.root))
                case .stats: StatsView()
                case .settings: SettingsView()
                }
            }
            .fontDesign(.rounded).tint(Palette.main)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let folder): model.importFolder(folder)
            case .failure(let error): model.message = error.localizedDescription
            }
        }
        .alert("Flashcard Studio", isPresented: Binding { model.message != nil } set: { if !$0 { model.message = nil } }) {
            Button("OK") {}
        } message: { Text(model.message ?? "") }
    }

    private func names(_ deck: Deck) -> [String] { (deck.id.isEmpty ? [] : [deck.id]) + deck.decks.flatMap(names) }

    private var bar: some View {
        HStack(spacing: 4) {
            Text("Flashcards").heading(26).foregroundStyle(Palette.text).lineLimit(1).minimumScaleFactor(0.5)
            Spacer()
            icon("plus", "New card") { sheet = .add }
            icon("folder.badge.plus", "Copy in a folder of notes") { importing = true }
            icon("chart.bar.fill", "Statistics") { sheet = .stats }
            icon("gearshape.fill", "Settings") { sheet = .settings }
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

    private var decks: some View {
        let count = model.due(model.root)
        return Pages(side: count > 0 ? SideAction(symbol: "play.fill", label: "Study now") { begin(model.root) } : nil) {
            today(count)
        } right: {
            Text("Decks").topicLine()
            ForEach(rows(top.decks.isEmpty ? [top] : top.decks, 0), id: \.deck.id) { row(for: $0.deck, $0.depth) }
        } actions: {
            if count > 0 { Button("Study now") { begin(model.root) }.buttonStyle(.main) }
        }
    }

    private func today(_ count: Int) -> some View {
        let counts = model.counts[model.root.id] ?? (0, 0, 0)
        return VStack(alignment: .leading, spacing: 14) {
            Text("Today").topicLine()
            Text(count == 0 ? "All done" : count == 1 ? "1 card to study" : "\(count) cards to study").heading(30).foregroundStyle(Palette.text)
                .accessibilityIdentifier("today")
            Row(spacing: 10) {
                stat(counts.new, "new", Palette.blueInk, Palette.blueSoft)
                stat(counts.learning, "learning", Palette.orangeInk, Palette.orangeSoft)
                stat(counts.reviews, "to review", Palette.greenInk, Palette.greenSoft)
            }
            if let stats = model.stats {
                Text(stats.streak > 0 ? "\(stats.streak)-day streak · \(stats.today) answered today" : "Answer a card to start a streak.")
                    .font(.subheadline).foregroundStyle(Palette.muted)
            }
        }
        .cardStyle()
    }

    private func stat(_ value: Int, _ label: String, _ ink: Color, _ soft: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(value)").font(.title2.bold())
            Text(label).font(.caption)
        }
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity).padding(.vertical, 10)
        .background(soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func rows(_ decks: [Deck], _ depth: Int) -> [(deck: Deck, depth: Int)] {
        decks.flatMap { [($0, depth)] + (open.contains($0.id) ? rows($0.decks, depth + 1) : []) }
    }

    private func row(for deck: Deck, _ depth: Int) -> some View {
        let count = model.due(deck), isOpen = open.contains(deck.id)
        return HStack(spacing: 4) {
            Button { begin(deck) } label: {
                HStack(spacing: 10) {
                    Text(deck.name).font(.headline).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    if count > 0 {
                        Text("\(count)").font(.subheadline.bold()).foregroundStyle(Palette.violetInk)
                            .padding(.horizontal, 10).padding(.vertical, 4).background(Palette.violetSoft, in: Capsule())
                    } else {
                        Image(systemName: "checkmark").font(.subheadline.bold()).foregroundStyle(Palette.green)
                    }
                }
                .frame(minHeight: 48).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(count > 0 ? "\(deck.name), \(count) to study" : "\(deck.name), done for today")
            if !deck.decks.isEmpty {
                Button { withAnimation(.spring(duration: 0.3)) { if isOpen { open.remove(deck.id) } else { open.insert(deck.id) } } } label: {
                    Image(systemName: "chevron.down").font(.subheadline.bold()).foregroundStyle(Palette.muted)
                        .rotationEffect(.degrees(isOpen ? 180 : 0)).frame(width: 44, height: 48)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(isOpen ? "Hide the decks in \(deck.name)" : "Show the decks in \(deck.name)")
            }
        }
        .padding(.leading, 14).padding(.trailing, deck.decks.isEmpty ? 14 : 2)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.edge, lineWidth: 1.5))
        .padding(.leading, CGFloat(depth) * 16)
    }

    private func begin(_ deck: Deck) {
        Task {
            guard let (name, session) = await model.begin(deck.id) else { return }
            // Something else was opened in the meantime, so the cards could not come up
            guard sheet == nil, !importing, model.message == nil else { return model.endStudy() }
            study = Study(name: name, model: StudyModel(session))
        }
    }
}
