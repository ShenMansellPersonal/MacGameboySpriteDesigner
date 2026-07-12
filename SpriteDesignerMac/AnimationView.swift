import SwiftUI
import UniformTypeIdentifiers

// MARK: - Animation tab

struct AnimationView: View {
    @EnvironmentObject var store: SpriteStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("ANIMATIONS")
                    .font(.system(.caption2, design: .monospaced)).tracking(1)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Drag actors from the strip above into an animation.")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            if store.animations.isEmpty {
                Text("No animations yet. Click “+ Add animation”, then drag actors in.")
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            } else {
                ForEach(Array(store.animations.enumerated()), id: \.element.id) { index, _ in
                    AnimationCardView(index: index)
                }
            }

            Button(action: store.addAnimation) {
                Label("Add animation", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)

            Text("Each frame plays for N display frames at 60 fps. Drag frames to reorder, × to remove.")
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: 920, alignment: .leading)
    }
}

// MARK: - Actor drag source
//
// Shown as the top strip on the Animation tab (replacing the sprite strip), so
// actors can be dragged straight into an animation's frame list.

struct ActorStripView: View {
    @EnvironmentObject var store: SpriteStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("ACTORS")
                    .font(.system(.caption2, design: .monospaced)).tracking(1)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(store.actors.count) actor\(store.actors.count == 1 ? "" : "s")")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            if store.actors.isEmpty {
                Text("No actors yet — build them in the Actors tab, then drag them into an animation.")
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(Array(store.actors.enumerated()), id: \.element.id) { idx, actor in
                            VStack(spacing: 4) {
                                ActorCanvas(parts: store.resolvedParts(of: actor))
                                    .frame(width: 56, height: 56)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.border, lineWidth: 1))
                                Text(actor.name)
                                    .font(.system(.caption2, design: .monospaced))
                                    .lineLimit(1).truncationMode(.tail)
                                    .frame(maxWidth: 60)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(6)
                            .frame(width: 72)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Palette.tileBG))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.border, lineWidth: 1))
                            .help("Drag into an animation below to add a frame")
                            .onDrag { NSItemProvider(object: "actor:\(idx)" as NSString) }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.panel))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.border, lineWidth: 1))
        .frame(maxWidth: 920)
    }
}

// MARK: - One animation card

private struct AnimationCardView: View {
    @EnvironmentObject var store: SpriteStore
    let index: Int

    private var nameBinding: Binding<String> {
        Binding(get: { store.animations[safe: index]?.name ?? "" },
                set: { store.renameAnimation(at: index, $0) })
    }

    var body: some View {
        // The card may be re-rendered with a stale index during deletion, before
        // ForEach prunes it — bail out if the animation no longer exists.
        if let anim = store.animations[safe: index] {
            card(anim)
        }
    }

    @ViewBuilder
    private func card(_ anim: Animation) -> some View {
        let total = anim.frames.reduce(0) { $0 + $1.count }

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                AnimPreview(index: index)
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.border, lineWidth: 1))

                TextField("anim_name", text: nameBinding)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: 220)

                Spacer()

                Text("\(anim.frames.count) frame\(anim.frames.count == 1 ? "" : "s") · \(total)f (\(String(format: "%.2f", Double(total) / 60.0))s)")
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.secondary)

                Button("Delete") { store.deleteAnimation(at: index) }
                    .font(.system(.callout, design: .monospaced))
            }

            FramesRow(animIndex: index)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.panel))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.border, lineWidth: 1))
    }
}

// MARK: - Looping preview

private struct AnimPreview: View {
    @EnvironmentObject var store: SpriteStore
    let index: Int

    var body: some View {
        TimelineView(.animation) { context in
            Canvas { ctx, size in
                drawChecker(ctx, size, squares: 8)
                guard let anim = store.animations[safe: index] else { return }
                let frames = anim.frames
                let total = frames.reduce(0) { $0 + $1.count }
                guard total > 0 else { return }

                let tick = Int(context.date.timeIntervalSinceReferenceDate * 60)
                let pos = tick % total
                var acc = 0
                var actorID = frames[0].actorID
                for f in frames {
                    acc += f.count
                    if pos < acc { actorID = f.actorID; break }
                }
                if let actor = store.actor(id: actorID) {
                    drawActor(store.resolvedParts(of: actor), ctx, size)
                }
            }
        }
    }
}

// MARK: - Frame list (drop target)

private struct FramesRow: View {
    @EnvironmentObject var store: SpriteStore
    let animIndex: Int
    @State private var targeted = false

    var body: some View {
        if let anim = store.animations[safe: animIndex] {
            rowContent(anim.frames)
        }
    }

    @ViewBuilder
    private func rowContent(_ frames: [AnimFrame]) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [5]))
                .foregroundStyle(targeted ? Color.accentColor : Palette.border)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(targeted ? Color.accentColor.opacity(0.08) : .clear)
                )

            if frames.isEmpty {
                Text("Drag actors here")
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(frames.enumerated()), id: \.element.id) { fi, _ in
                            FrameView(animIndex: animIndex, frameIndex: fi)
                        }
                    }
                    .padding(10)
                }
            }
        }
        .frame(minHeight: 96)
        .onDrop(of: [.text], delegate: FrameDropDelegate(
            store: store, animIndex: animIndex, insertIndex: nil, targeted: $targeted))
    }
}

// MARK: - One frame

private struct FrameView: View {
    @EnvironmentObject var store: SpriteStore
    let animIndex: Int
    let frameIndex: Int
    @State private var hovering = false
    @State private var dropTargeted = false

    static let countFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.minimum = 1; f.maximum = 255; f.allowsFloats = false
        return f
    }()

    private var countBinding: Binding<Int> {
        Binding(get: { store.animations[safe: animIndex]?.frames[safe: frameIndex]?.count ?? 1 },
                set: { store.setFrameCount(animIndex: animIndex, frameIndex: frameIndex, $0) })
    }

    var body: some View {
        if let frame = store.animations[safe: animIndex]?.frames[safe: frameIndex] {
            frameContent(frame)
        }
    }

    @ViewBuilder
    private func frameContent(_ frame: AnimFrame) -> some View {
        let actor = store.actor(id: frame.actorID)

        VStack(spacing: 5) {
            ActorCanvas(parts: actor.map { store.resolvedParts(of: $0) } ?? [])
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.border, lineWidth: 1))

            Text(actor?.name ?? "?")
                .font(.system(.caption2, design: .monospaced))
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: 56)
                .foregroundStyle(.secondary)

            HStack(spacing: 3) {
                TextField("", value: countBinding, formatter: Self.countFormatter)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.center)
                    .font(.system(.caption2, design: .monospaced))
                    .frame(width: 38)
                Text("f").font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary)
            }
        }
        .padding(6)
        .frame(width: 70)
        .background(RoundedRectangle(cornerRadius: 7).fill(Palette.tileBG))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Palette.border, lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { store.removeFrame(animIndex: animIndex, frameIndex: frameIndex) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .red)
                }
                .buttonStyle(.plain)
                .offset(x: 6, y: -6)
                .help("Remove frame")
            }
        }
        // Insertion indicator: a bar in the leading gap shows the frame will land here.
        .overlay(alignment: .leading) {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.accentColor)
                    .frame(width: 3)
                    .offset(x: -5.5)
            }
        }
        .onHover { hovering = $0 }
        .onDrag { NSItemProvider(object: "frame:\(animIndex):\(frameIndex)" as NSString) }
        .onDrop(of: [.text], delegate: FrameDropDelegate(
            store: store, animIndex: animIndex, insertIndex: frameIndex, targeted: $dropTargeted))
    }
}

// MARK: - Drop handling

private struct FrameDropDelegate: DropDelegate {
    let store: SpriteStore
    let animIndex: Int
    let insertIndex: Int?          // nil = drop at end of the list
    var targeted: Binding<Bool>?

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.text]) }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func dropEntered(info: DropInfo) { targeted?.wrappedValue = true }
    func dropExited(info: DropInfo) { targeted?.wrappedValue = false }

    func performDrop(info: DropInfo) -> Bool {
        targeted?.wrappedValue = false
        guard let provider = info.itemProviders(for: [.text]).first else { return false }
        let ai = animIndex
        let fixed = insertIndex
        provider.loadObject(ofClass: NSString.self) { obj, _ in
            guard let payload = obj as? String else { return }
            DispatchQueue.main.async {
                let insert = fixed ?? (ai < store.animations.count ? store.animations[ai].frames.count : 0)
                applyFrameDrop(payload, store: store, animIndex: ai, insert: insert)
            }
        }
        return true
    }
}

private func applyFrameDrop(_ payload: String, store: SpriteStore, animIndex ai: Int, insert: Int) {
    let parts = payload.split(separator: ":").map(String.init)
    switch parts.first {
    case "actor":
        if parts.count == 2, let ci = Int(parts[1]) {
            store.addFrame(toAnim: ai, actorIndex: ci, at: insert)
        }
    case "frame":
        if parts.count == 3, let fa = Int(parts[1]), let ff = Int(parts[2]) {
            store.moveFrame(fromAnim: fa, frameIndex: ff, toAnim: ai, at: insert)
        }
    default:
        break
    }
}
