import SwiftUI

enum EditorTab: String, CaseIterable, Identifiable {
    case edit = "Edit"
    case actors = "Actors"
    case animation = "Animation"
    var id: String { rawValue }
}

struct ContentView: View {
    @EnvironmentObject var store: SpriteStore
    @State private var tab: EditorTab = .edit

    private var sizeBinding: Binding<SpriteSize> {
        Binding(get: { store.spriteSize }, set: { store.setSpriteSize($0) })
    }

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Text("2BPP SPRITE DESIGNER")
                    .font(.system(.title3, design: .monospaced).weight(.semibold))
                HStack(spacing: 12) {
                    Text("8 × \(store.spriteSize.height) · 4 colors · 2 bits per pixel")
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Picker("", selection: sizeBinding) {
                        ForEach(SpriteSize.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 140)
                }
            }

            // Top strip is the drag source: actors on the Animation tab (drag into
            // an animation), sprites elsewhere (edit / build actors).
            if tab == .animation {
                ActorStripView()
            } else {
                SpriteStripView()
            }

            Picker("", selection: $tab) {
                ForEach(EditorTab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 360)

            switch tab {
            case .edit:
                HStack(alignment: .top, spacing: 24) {
                    PixelGridView()
                    PaletteView()
                    ControlsView()
                }
            case .actors:
                ScrollView { ActorsView() }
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
