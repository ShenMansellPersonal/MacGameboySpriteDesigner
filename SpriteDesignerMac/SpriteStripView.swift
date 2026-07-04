import SwiftUI
import UniformTypeIdentifiers

struct SpriteStripView: View {
    @EnvironmentObject var store: SpriteStore
    @State private var dragging: Int?
    @State private var dropTarget: Int?

    private var nameBinding: Binding<String> {
        Binding(get: { store.active.name },
                set: { store.renameActive($0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("SPRITES")
                    .font(.system(.caption2, design: .monospaced)).tracking(1)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(store.sprites.count) sprite\(store.sprites.count == 1 ? "" : "s")")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Text("Name").font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                TextField("sprite_0", text: nameBinding)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: 260)
                Button("Duplicate", action: store.duplicateActive)
                    .font(.system(.callout, design: .monospaced))
                Spacer()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(Array(store.sprites.enumerated()), id: \.element.id) { idx, _ in
                        ThumbView(index: idx, dragging: $dragging, dropTarget: $dropTarget)
                    }
                    addTile
                }
                .padding(.vertical, 2)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.panel))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.border, lineWidth: 1))
        .frame(maxWidth: 920)
    }

    private var addTile: some View {
        Button(action: store.addSprite) {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [4]))
                .foregroundStyle(.secondary)
                .frame(width: 72, height: 86)
                .overlay(Image(systemName: "plus").font(.title2).foregroundStyle(.secondary))
        }
        .buttonStyle(.plain)
    }
}

private struct ThumbView: View {
    @EnvironmentObject var store: SpriteStore
    let index: Int
    @Binding var dragging: Int?
    @Binding var dropTarget: Int?
    @State private var hovering = false

    var body: some View {
        // May briefly re-render with a stale index during deletion.
        if let sprite = store.sprites[safe: index] {
            tile(sprite)
        }
    }

    @ViewBuilder
    private func tile(_ sprite: Sprite) -> some View {
        let selected = store.activeIndex == index

        VStack(spacing: 4) {
            SpriteCanvas(pixels: sprite.pixels)
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.border, lineWidth: 1))

            Text(sprite.name)
                .font(.system(.caption2, design: .monospaced))
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: 60)
                .foregroundStyle(selected ? .primary : .secondary)
        }
        .padding(6)
        .frame(width: 72)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.accentColor.opacity(0.15) : Palette.tileBG))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(borderColor, lineWidth: 2)
        )
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { store.deleteSprite(at: index) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .red)
                }
                .buttonStyle(.plain)
                .offset(x: 6, y: -6)
                .help("Delete sprite")
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { store.select(index) }
        .onDrag {
            dragging = index
            return NSItemProvider(object: "sprite:\(index)" as NSString)
        }
        .onDrop(of: [.text], delegate: ReorderDropDelegate(
            index: index, dragging: $dragging, dropTarget: $dropTarget, move: store.move))
    }

    private var borderColor: Color {
        if store.activeIndex == index { return .accentColor }
        if dropTarget == index { return Palette.dropHint }
        return .clear
    }
}

private struct ReorderDropDelegate: DropDelegate {
    let index: Int
    @Binding var dragging: Int?
    @Binding var dropTarget: Int?
    let move: (Int, Int) -> Void

    func validateDrop(info: DropInfo) -> Bool { dragging != nil }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func dropEntered(info: DropInfo) {
        if let d = dragging, d != index { dropTarget = index }
    }
    func dropExited(info: DropInfo) {
        if dropTarget == index { dropTarget = nil }
    }
    func performDrop(info: DropInfo) -> Bool {
        guard let from = dragging else { return false }
        move(from, index)
        dragging = nil
        dropTarget = nil
        return true
    }
}
