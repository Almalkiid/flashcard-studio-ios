import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("readAloud") private var readAloud = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Each day") {
                Stepper("New cards: \(model.settings.limits.newCards)", value: $model.settings.limits.newCards, in: 0...500, step: 5)
                Stepper("Reviews: \(model.settings.limits.reviews)", value: $model.settings.limits.reviews, in: 0...2000, step: 25)
                Toggle("New cards in order", isOn: $model.newInOrder)
            }
            Section {
                Stepper("Remember \(Int((model.settings.schedule.retention * 100).rounded()))%", value: $model.settings.schedule.retention, in: 0.8...0.95, step: 0.01)
            } header: { Text("Goal") } footer: { Text("How many of the cards you want to still know when they come back. A higher goal means more reviews. Dates are set by FSRS-7.") }
            Section { Toggle("Read cards aloud by themselves", isOn: $readAloud) } footer: {
                Text("Uses the best voice on this phone. Better ones can be downloaded in the Settings app, under Accessibility, in the spoken content voices.")
            }
            Section { Toggle("==Highlights== are blanks", isOn: $model.highlights) } footer: {
                Text("{{Words like this}} are always blanks to fill in. A card with both kinds is only asked when this is on, and only if it was not studied before with one kind."
                    + (model.leftOut > 0 ? " Left out now: \(model.leftOut). Writing all blanks in a card as {{…}} brings it back." : ""))
            }
            Section {
                Button("Add the sample deck") { model.addSample(); dismiss() }
            } footer: {
                Text("Your cards are Markdown notes in the Files app, in On My iPhone › Flashcard Studio › Decks. Deleting the app deletes them, so keep a copy.")
            }
        }
        .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
    }
}
