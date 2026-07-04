import SwiftUI

@main
struct SpriteDesignerMacApp: App {
    @StateObject private var store = SpriteStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Open Sheet…") { store.loadSheet() }
                    .keyboardShortcut("o", modifiers: .command)
                Button("Save Sheet…") { store.saveSheet() }
                    .keyboardShortcut("s", modifiers: .command)
                Divider()
                Button("Export GBDK (.c + .h)…") { store.exportGBDK() }
                    .keyboardShortcut("e", modifiers: .command)
                Divider()
            }
        }
    }
}
