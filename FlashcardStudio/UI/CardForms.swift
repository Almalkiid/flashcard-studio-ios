import SwiftUI

struct AddCardView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let decks: [String]
    @AppStorage("lastDeck") private var deck = ""
    @State private var front = ""
    @State private var back = ""
    @State private var problem: String?
    @State private var added = 0
    @FocusState private var onFront: Bool

    var body: some View {
        Form {
            Section("Question") { TextField("What do you want to remember?", text: $front, axis: .vertical).lineLimit(2...8).focused($onFront) }
            Section("Answer") { TextField("The answer", text: $back, axis: .vertical).lineLimit(2...12) }
            Section {
                Picker("Deck", selection: $deck) {
                    Text("My cards").tag("")
                    ForEach(decks.filter { $0 != "My cards" }, id: \.self) { Text($0.replacingOccurrences(of: "/", with: " › ")).tag($0) }
                }
                .pickerStyle(.navigationLink)
            } footer: { Text(added == 0 ? "Saved in “New cards” in that deck. **Bold** and - lists work." : added == 1 ? "1 card added." : "\(added) cards added.") }
            if let problem { Text(problem).foregroundStyle(Palette.redInk) }
        }
        .navigationTitle("New card").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") {
                    problem = model.addCard(front: front, back: back, deck: deck)
                    if problem == nil { front = ""; back = ""; added += 1; onFront = true }
                }
                .disabled(front.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || back.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .onAppear {
            if !decks.contains(deck) { deck = "" }
            onFront = true
        }
        .interactiveDismissDisabled(!front.isEmpty || !back.isEmpty)
    }
}

struct EditCardView: View {
    @Environment(\.dismiss) private var dismiss
    @State var text: String
    @State private var problem: String?
    /// Nil when saved, otherwise what is wrong
    let save: (String) -> String?

    var body: some View {
        Form {
            Section {
                TextEditor(text: $text).font(.system(.body, design: .monospaced)).frame(minHeight: 260)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
            } footer: { Text("The card as it is in the note. Its schedule is kept.") }
            if let problem { Text(problem).foregroundStyle(Palette.redInk) }
        }
        .navigationTitle("Edit card").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { problem = save(text); if problem == nil { dismiss() } } }
        }
    }
}
