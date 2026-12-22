import SwiftUI

/// What is on screen while studying. The session itself is not observed, so each step copies what the screen needs.
@MainActor @Observable
final class StudyModel {
    @ObservationIgnored let session: ReviewSession
    private(set) var card: Card?
    private(set) var front = ""
    private(set) var back = ""
    private(set) var choice: MultipleChoice?
    /// The order the choices are shown in
    private(set) var order: [Int] = []
    private(set) var left = 0
    private(set) var answered = 0
    private(set) var flag = 0
    private(set) var canUndo = false
    private(set) var next: Millis?
    var picked: Set<Int> = []
    var isShown = false
    var message: String?
    /// Changes with every card, for the animation between them
    private(set) var turn = 0
    private var datesWorkedOut = 0
    @ObservationIgnored private var gate = TapGate()

    init(_ session: ReviewSession) {
        self.session = session
        refresh()
    }

    /// Only the nearest heading, so it stays on one line
    var headings: String { card?.question.headings.last ?? "" }
    /// How far this sitting is, from 0 to 1
    var share: Double { answered + left == 0 ? 0 : Double(answered) / Double(answered + left) }
    var isRight: Bool? { isShown ? choice?.isRight(picked) : nil }
    func label(_ grade: Grade) -> String {
        _ = datesWorkedOut
        guard let due = session.answers[grade]?.due else { return "" }
        return shortInterval(Date().timeIntervalSince1970 * 1000, due)
    }

    private func refresh() {
        Speaker.shared.stop()
        card = session.current
        copyText()
        order = Array((choice?.options ?? []).indices).shuffled()
        picked = []
        isShown = false
        turn += 1
        copyState()
        if card != nil, UserDefaults.standard.bool(forKey: "readAloud") { Speaker.shared.read(spoken(front)) }
    }
    private func copyText() {
        front = card?.front ?? ""
        back = card?.back ?? ""
        choice = card?.question.kind == .cloze ? nil : MultipleChoice(back)
    }
    private func copyState() {
        let left = session.left
        self.left = left.new + left.learning + left.reviews
        answered = session.answered
        canUndo = session.canUndo
        next = session.nextLearning
        flag = card?.meta.flag ?? 0
    }

    /// Runs a step once for a double tap, and shows what went wrong.
    private func step(_ action: () throws -> Void) {
        guard gate.pass() else { return }
        do { try action() } catch { message = "Not saved: \(error.localizedDescription)" }
    }

    func show() {
        guard gate.pass() else { return }
        isShown = true
        if UserDefaults.standard.bool(forKey: "readAloud") { Speaker.shared.read(spokenBack) }
    }
    func pick(_ option: Int) {
        guard !isShown, let choice else { return }
        if choice.severalRight { picked.formSymmetricDifference([option]) } else { picked = [option]; show() }
    }
    var spokenBack: String {
        guard let choice else { return spoken(back) }
        return spoken(choice.options.filter(\.correct).map(\.text).joined(separator: "\n\n") + "\n\n" + choice.explanation)
    }

    func answer(_ grade: Grade) {
        step {
            switch try session.answer(grade) {
            case .saved: break
            case .setAside: message = "This card keeps being forgotten, so it was set aside. Undo brings it back now; later you find it in Statistics."
            case .noteChanged: message = "This card was changed in its note, so the answer was not saved."
            }
            refresh()
        }
    }
    func undo() {
        step {
            if try !session.undoLast() { message = "The note has changed since, so that could not be taken back." }
            refresh()
        }
    }
    func mark(_ mark: ReviewSession.Mark) {
        step {
            guard try session.mark(mark) else { message = "This card was changed in its note, so nothing was saved."; return }
            if case .flag = mark { copyState() } else { refresh() }
        }
    }
    func reword(_ text: String, _ syntax: CardSyntax) -> String? {
        do {
            guard try session.reword(text, syntax: syntax) else {
                return "This would no longer be read as the same card. Keep the line with “?” or the “::”, and leave no empty lines."
            }
        } catch { return error.localizedDescription }
        copyText()
        order = Array((choice?.options ?? []).indices)
        picked = []
        // The choices may be different now, so they are asked again
        if choice != nil { isShown = false }
        copyState()
        return nil
    }
    func again() { session.advance(); refresh() }
    /// Back in the app: a learning card can be ready, a new day begun, or the dates on the buttons old.
    func wake() {
        if card == nil { again() } else { session.refreshDates(); datesWorkedOut += 1 }
    }
}

struct StudyView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.book) private var book
    @Environment(\.dynamicTypeSize) private var type
    @Environment(AppModel.self) private var app
    let name: String
    let model: StudyModel
    @State private var isEditing = false

    var body: some View {
        VStack(spacing: 0) {
            bar
            if model.card != nil { sitting }
            if model.card == nil { done } else { card }
        }
        .background(Palette.bg.ignoresSafeArea())
        .onDisappear { Speaker.shared.stop() }
        .onChange(of: phase) { _, now in if now == .active { model.wake() } }
        .sheet(isPresented: $isEditing) {
            if let question = model.card?.question {
                NavigationStack { EditCardView(text: question.text) { model.reword($0, app.syntax) } }.fontDesign(.rounded).tint(Palette.main)
            }
        }
        .alert("Flashcard Studio", isPresented: Binding { model.message != nil } set: { if !$0 { model.message = nil } }) {
            Button("OK") {}
        } message: { Text(model.message ?? "") }
    }

    private var bar: some View {
        HStack(spacing: 4) {
            Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44) }
                .accessibilityLabel("Close")
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.headline).foregroundStyle(Palette.text).lineLimit(1)
                Text(model.left == 1 ? "1 card left" : "\(model.left) cards left").font(.caption).foregroundStyle(Palette.muted)
            }
            Spacer()
            Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44) }
                .disabled(!model.canUndo).opacity(model.canUndo ? 1 : 0.3).accessibilityLabel("Undo")
            if model.card != nil { menu }
        }
        .foregroundStyle(Palette.main)
        .padding(.horizontal, 12).padding(.vertical, 4)
    }

    private var sitting: some View {
        GeometryReader { geo in
            Capsule().fill(Palette.track).overlay(alignment: .leading) { Capsule().fill(Palette.green).frame(width: geo.size.width * model.share) }
        }
        .frame(height: 6)
        .padding(.horizontal, 18).padding(.bottom, 6)
        .animation(.spring(duration: 0.4), value: model.share)
        .accessibilityHidden(true)
    }

    private static let flags = [(1, "Red"), (2, "Orange"), (3, "Green"), (4, "Blue")]
    private var menu: some View {
        Menu {
            Button("Edit card", systemImage: "pencil") { isEditing = true }
            Menu("Flag", systemImage: "flag") {
                ForEach(Self.flags, id: \.0) { flag in Button(flag.1) { model.mark(.flag(flag.0)) } }
                if model.flag > 0 { Button("No flag") { model.mark(.flag(0)) } }
            }
            Button("Not today", systemImage: "moon") { model.mark(.buryUntilTomorrow) }
            Button("Set aside", systemImage: "pause.circle") { model.mark(.suspend) }
        } label: {
            Image(systemName: "ellipsis.circle").font(.system(size: 19, weight: .semibold)).frame(width: 44, height: 44)
        }
        .accessibilityLabel("Card options")
    }

    // MARK: The card

    private var card: some View {
        Pages(reveal: model.isShown, side: side) {
            question
        } right: {
            if let choice = model.choice { choices(choice) }
            else if model.isShown { answer(model.back, spoken: model.spokenBack).id("verdict") }
            else if book {
                Text("Think of the answer first.").font(.subheadline).foregroundStyle(Palette.muted).frame(maxWidth: .infinity)
            }
        } actions: {
            if model.isShown { grades }
            else if model.choice == nil { Button("Show answer") { model.show() }.buttonStyle(.main) }
            else if model.choice?.severalRight == true { Button("Check") { model.show() }.buttonStyle(.main).disabled(model.picked.isEmpty) }
        }
        .id(model.turn)
        .transition(.opacity)
        .animation(.spring(duration: 0.3), value: model.isShown)
        .animation(.easeOut(duration: 0.2), value: model.turn)
    }

    private var side: SideAction? {
        guard !model.isShown else { return nil }
        if model.choice == nil { return SideAction(symbol: "eye.fill", label: "Show answer") { model.show() } }
        return model.choice?.severalRight == true ? SideAction(symbol: "checkmark", label: "Check", enabled: !model.picked.isEmpty) { model.show() } : nil
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                HStack(spacing: 6) {
                    if model.flag > 0 {
                        Image(systemName: "flag.fill").foregroundStyle([Palette.red, Palette.orange, Palette.green, Palette.accent][min(model.flag, 4) - 1])
                            .accessibilityLabel("Flag: \(Self.flags.first { $0.0 == model.flag }?.1 ?? "other")")
                    }
                    Text(model.headings.isEmpty ? "Question" : Inline.read(model.headings)).font(.footnote.weight(.semibold)).foregroundStyle(Palette.muted).lines(1)
                }
                .padding(.top, 12)
                Spacer()
                SpeakButton(text: spoken(model.front), label: "Read the question aloud")
            }
            CardTextView(model.front, size: .title3)
        }
        .cardStyle()
        .accessibilityIdentifier("question")
    }

    private func answer(_ text: String, spoken: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Answer").topicLine()
                Spacer()
                SpeakButton(text: spoken, label: "Read the answer aloud")
            }
            CardTextView(text, leads: true)
        }
        .cardStyle()
    }

    @ViewBuilder
    private func choices(_ choice: MultipleChoice) -> some View {
        if !choice.lead.isEmpty { CardTextView(choice.lead) }
        if choice.severalRight { Text("Choose all that are right.").font(.subheadline).foregroundStyle(Palette.muted) }
        ForEach(Array(model.order.enumerated()), id: \.element) { place, at in option(choice.options[at], at, place) }
        if let right = model.isRight {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(right ? "Right" : "Not quite", systemImage: right ? "checkmark.circle.fill" : "arrow.counterclockwise.circle.fill")
                        .font(.headline).foregroundStyle(right ? Palette.greenInk : Palette.retryInk)
                        .accessibilityIdentifier("verdict")
                    Spacer()
                    SpeakButton(text: model.spokenBack, label: "Read the answer aloud")
                }
                if !choice.explanation.isEmpty { CardTextView(choice.explanation) }
            }
            .cardStyle()
            .id("verdict")
        }
    }

    private func option(_ option: MultipleChoice.Option, _ at: Int, _ place: Int) -> some View {
        let picked = model.picked.contains(at), shown = model.isShown
        let (soft, edge): (Color, Color) = shown && option.correct ? (Palette.greenSoft, Palette.green)
            : shown && picked ? (Palette.retrySoft, Palette.retry) : picked ? (Palette.violetSoft, Palette.main) : (Palette.card, Palette.edge)
        return Button { model.pick(at) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Group {
                    if shown && option.correct { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.green) }
                    else if shown && picked { Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.retry) }
                    else { Text(["A", "B", "C", "D", "E", "F", "G", "H"][place % 8]).foregroundStyle(Palette.muted) }
                }
                .font(.headline).frame(minWidth: 24)
                CardTextView(option.text)
            }
            .padding(14).frame(minHeight: 52)
            .background(soft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(edge, lineWidth: 2))
        }
        .buttonStyle(PressStyle())
        .allowsHitTesting(!shown)
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityValue(shown ? option.correct ? "Right answer" : picked ? "Your choice, not right" : "" : "")
    }

    private var grades: some View {
        // Four in a row, or two rows of two at very large text, so the answer stays in view
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: type.isAccessibilitySize || model.session.isPractice ? 2 : 4), spacing: 8) {
            grade(.again, "Again", Palette.redInk, Palette.redSoft)
            // Practice sets no dates, so there is only known or not
            if !model.session.isPractice { grade(.hard, "Hard", Palette.orangeInk, Palette.orangeSoft) }
            grade(.good, model.session.isPractice ? "Got it" : "Good", Palette.greenInk, Palette.greenSoft)
            if !model.session.isPractice { grade(.easy, "Easy", Palette.blueInk, Palette.blueSoft) }
        }
    }

    private func grade(_ grade: Grade, _ name: String, _ ink: Color, _ soft: Color) -> some View {
        // After a multiple choice question, the grade that fits the result stands out
        let fits = model.isRight.map { $0 ? grade == .good : grade == .again } ?? false
        return Button { model.answer(grade) } label: {
            VStack(spacing: 2) {
                Text(name).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                if !model.session.isPractice { Text(model.label(grade)).font(.caption) }
            }
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(soft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(ink.opacity(fits ? 1 : 0.25), lineWidth: fits ? 2.5 : 1.5))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(model.session.isPractice ? name : "\(name), next in \(model.label(grade))")
        .accessibilityIdentifier(name)
    }

    // MARK: The end

    private var done: some View {
        ScrollView {
            VStack(spacing: 14) {
                Image(systemName: model.next == nil ? "checkmark.seal.fill" : "clock.fill").font(.system(size: 56)).foregroundStyle(Palette.green).accessibilityHidden(true)
                Text(model.next == nil ? "Done for now" : "A short break").heading(28).foregroundStyle(Palette.text)
                Text(model.next.map { "The next card comes back at \(Date(timeIntervalSince1970: $0 / 1000).formatted(date: .omitted, time: .shortened))." }
                    ?? (model.session.answered == 1 ? "You answered 1 card." : "You answered \(model.session.answered) cards."))
                    .foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                if model.next != nil { Button("Look again") { model.again() }.buttonStyle(.soft) }
                Button("Back to courses") { dismiss() }.buttonStyle(.main)
            }
            .padding(24).frame(maxWidth: 420).frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
    }
}
