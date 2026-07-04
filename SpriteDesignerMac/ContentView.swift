import SwiftUI

enum EditorTab: String, CaseIterable, Identifiable {
    case edit = "Edit"
    case animation = "Animation"
    var id: String { rawValue }
}

struct ContentView: View {
    @EnvironmentObject var store: SpriteStore
    @State private var tab: EditorTab = .edit

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 2) {
                Text("2BPP SPRITE DESIGNER")
                    .font(.system(.title3, design: .monospaced).weight(.semibold))
                Text("16 × 16 · 4 colors · 2 bits per pixel")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            // Sprite strip stays visible in both tabs — it's the drag source.
            SpriteStripView()

            Picker("", selection: $tab) {
                ForEach(EditorTab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 320)

            switch tab {
            case .edit:
                HStack(alignment: .top, spacing: 24) {
                    PixelGridView()
                    PaletteView()
                    ControlsView()
                }
            case .animation:
                ScrollView { AnimationView() }
            }

            Spacer(minLength: 0)

            Text(store.status.isEmpty ? " " : store.status)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.tint)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(24)
        .frame(minWidth: 1000, minHeight: 700)
    }
}

#Preview {
    ContentView()
        .environmentObject(SpriteStore())
}
