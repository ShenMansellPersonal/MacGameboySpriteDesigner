import SwiftUI
import UniformTypeIdentifiers

// MARK: - Actors tab
//
// An actor is a composite of sprites placed at pixel offsets. Sprites are dragged
// in from the always-visible sprite strip (payload "sprite:<idx>"); each part
// carries an (dx, dy) offset from the actor's top-left corner.

struct ActorsView: View {
    @EnvironmentObject var store: SpriteStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("ACTORS")
                    .font(.system(.caption2, design: .monospaced)).tracking(1)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Drag sprites from the strip above into an actor, then set each offset.")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            if store.actors.isEmpty {
                Text("No actors yet. Click “+ Add actor”, then drag sprites in.")
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            } else {
                ForEach(Array(store.actors.enumerated()), id: \.element.id) { index, _ in
                    ActorCardView(index: index)
                }
            }

            Button(action: store.addActor) {
                Label("Add actor", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: 920, alignment: .leading)
    }
}

// MARK: - One actor card

private struct ActorCardView: View {
    @EnvironmentObject var store: SpriteStore
    let index: Int

    private var nameBinding: Binding<String> {
        Binding(get: { store.actors[safe: index]?.name ?? "" },
                set: { store.renameActor(at: index, $0) })
    }

    var body: some View {
        if let actor = store.actors[safe: index] {
            card(actor)
        }
    }

    @ViewBuilder
    private func card(_ actor: Actor) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                ActorCanvas(parts: store.resolvedParts(of: actor))
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.border, lineWidth: 1))

                TextField("actor_name", text: nameBinding)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: 220)

                Spacer()

                Text("\(actor.parts.count) part\(actor.parts.count == 1 ? "" : "s")")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)

                Button("Delete") { store.deleteActor(at: index) }
                    .font(.system(.callout, design: .monospaced))
            }

            PartsRow(actorIndex: index)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.panel))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.border, lineWidth: 1))
    }
}

// MARK: - Parts list (drop target for sprites)

private struct PartsRow: View {
    @EnvironmentObject var store: SpriteStore
    let actorIndex: Int
    @State private var targeted = false

    var body: some View {
        if let actor = store.actors[safe: actorIndex] {
            content(actor.parts)
        }
    }

    @ViewBuilder
    private func content(_ parts: [ActorPart]) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [5]))
                .foregroundStyle(targeted ? Color.accentColor : Palette.border)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(targeted ? Color.accentColor.opacity(0.08) : .clear)
                )

            if parts.isEmpty {
                Text("Drag sprites here")
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(parts.enumerated()), id: \.element.id) { pi, _ in
                            PartView(actorIndex: actorIndex, partIndex: pi)
                        }
                    }
                    .padding(10)
                }
            }
        }
        .frame(minHeight: 128)
        .onDrop(of: [.text], delegate: PartDropDelegate(store: store, actorIndex: actorIndex, targeted: $targeted))
    }
}

// MARK: - One part (sprite thumbnail + offset steppers)

private struct PartView: View {
    @EnvironmentObject var store: SpriteStore
    let actorIndex: Int
    let partIndex: Int
    @State private var hovering = false

    static let offsetFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.minimum = 0; f.maximum = 255; f.allowsFloats = false
        return f
    }()

    private func dxBinding(_ part: ActorPart) -> Binding<Int> {
        Binding(get: { store.actors[safe: actorIndex]?.parts[safe: partIndex]?.dx ?? 0 },
                set: { store.setPartOffset(actor: actorIndex, part: partIndex, dx: $0, dy: part.dy) })
    }
    private func dyBinding(_ part: ActorPart) -> Binding<Int> {
        Binding(get: { store.actors[safe: actorIndex]?.parts[safe: partIndex]?.dy ?? 0 },
                set: { store.setPartOffset(actor: actorIndex, part: partIndex, dx: part.dx, dy: $0) })
    }

    var body: some View {
        if let part = store.actors[safe: actorIndex]?.parts[safe: partIndex] {
            content(part)
        }
    }

    @ViewBuilder
    private func content(_ part: ActorPart) -> some View {
        let sprite = store.sprite(id: part.spriteID)

        VStack(spacing: 5) {
            SpriteCanvas(pixels: sprite?.pixels ?? [UInt8](repeating: 0, count: store.spriteSize.pixelCount))
                .frame(width: 40, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.border, lineWidth: 1))

            Text(sprite?.name ?? "?")
                .font(.system(.caption2, design: .monospaced))
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: 60)
                .foregroundStyle(.secondary)

            HStack(spacing: 3) {
                Text("x").font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary)
                TextField("", value: dxBinding(part), formatter: Self.offsetFormatter)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.center)
                    .font(.system(.caption2, design: .monospaced))
                    .frame(width: 34)
            }
            HStack(spacing: 3) {
                Text("y").font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary)
                TextField("", value: dyBinding(part), formatter: Self.offsetFormatter)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.center)
                    .font(.system(.caption2, design: .monospaced))
                    .frame(width: 34)
            }
        }
        .padding(6)
        .frame(width: 72)
        .background(RoundedRectangle(cornerRadius: 7).fill(Palette.tileBG))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Palette.border, lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { store.removePart(actor: actorIndex, part: partIndex) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .red)
                }
                .buttonStyle(.plain)
                .offset(x: 6, y: -6)
                .help("Remove part")
            }
        }
        .onHover { hovering = $0 }
    }
}

// MARK: - Drop handling

private struct PartDropDelegate: DropDelegate {
    let store: SpriteStore
    let actorIndex: Int
    var targeted: Binding<Bool>

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.text]) }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .copy) }
    func dropEntered(info: DropInfo) { targeted.wrappedValue = true }
    func dropExited(info: DropInfo) { targeted.wrappedValue = false }

    func performDrop(info: DropInfo) -> Bool {
        targeted.wrappedValue = false
        guard let provider = info.itemProviders(for: [.text]).first else { return false }
        let ai = actorIndex
        provider.loadObject(ofClass: NSString.self) { obj, _ in
            guard let payload = obj as? String else { return }
            let parts = payload.split(separator: ":").map(String.init)
            guard parts.first == "sprite", parts.count == 2, let si = Int(parts[1]) else { return }
            DispatchQueue.main.async {
                store.addPart(toActor: ai, spriteIndex: si)
            }
        }
        return true
    }
}
