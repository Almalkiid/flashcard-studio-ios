import SwiftUI

@main
struct FlashcardStudioApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            BookReader { _ in HomeView() }
                .fontDesign(.rounded)
                .tint(Palette.main)
                .environment(model)
                .onChange(of: phase) { old, now in
                    if now == .background { Speaker.shared.stop() }
                    // The notes can be changed in the Files app
                    if now == .active, old == .background || old == .inactive { model.reload() }
                }
        }
    }
}
