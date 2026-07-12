import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Single source of truth for the editor. Sprites/animations are reference
/// types, so mutating their contents won't auto-publish — every mutation goes
/// through the store, which calls `objectWillChange` so SwiftUI re-renders.
final class SpriteStore: ObservableObject {
    @Published var sprites: [Sprite]
    @Published var actors: [Actor] = []
    @Published var animations: [Animation] = []
    @Published var spriteSize: SpriteSize = .s8x16
    @Published var activeIndex: Int = 0
    @Published var activeActorIndex: Int = 0
    @Published var currentColor: UInt8 = 3   // black
    @Published var status: String = ""
    @Published var sheetName: String = "spritesheet"

    private var flashToken = 0

    init() {
        sprites = [Sprite(name: "sprite_0", size: .s8x16)]
    }

    var active: Sprite { sprites[activeIndex] }

    // MARK: Painting

    func setPixel(_ index: Int, _ value: UInt8) {
        guard index >= 0, index < spriteSize.pixelCount else { return }
        guard active.pixels[index] != value else { return }
        objectWillChange.send()
        active.pixels[index] = value
    }

    // MARK: Edit operations (active sprite)

    private func mutatePixels(_ transform: ([UInt8]) -> [UInt8]) {
        objectWillChange.send()
        active.pixels = transform(active.pixels)
    }

    func clear() { mutatePixels { _ in [UInt8](repeating: 0, count: spriteSize.pixelCount) } }

    func fill() {
        let c = currentColor
        mutatePixels { _ in [UInt8](repeating: c, count: spriteSize.pixelCount) }
    }

    func flipHorizontal() {
        let h = spriteSize.height
        mutatePixels { p in
            var np = p
            for y in 0..<h {
                for x in 0..<spriteW { np[y * spriteW + x] = p[y * spriteW + (spriteW - 1 - x)] }
            }
            return np
        }
    }

    func flipVertical() {
        let h = spriteSize.height
        mutatePixels { p in
            var np = p
            for y in 0..<h {
                for x in 0..<spriteW { np[y * spriteW + x] = p[(h - 1 - y) * spriteW + x] }
            }
            return np
        }
    }

    /// Shift all pixels by (dx, dy). Pixels pushed off an edge are dropped; the
    /// new edge comes in transparent.
    func shift(dx: Int, dy: Int) {
        let h = spriteSize.height
        mutatePixels { p in
            var np = [UInt8](repeating: 0, count: spriteSize.pixelCount)
            for y in 0..<h {
                for x in 0..<spriteW {
                    let nx = x + dx, ny = y + dy
                    if nx >= 0, nx < spriteW, ny >= 0, ny < h {
                        np[ny * spriteW + nx] = p[y * spriteW + x]
                    }
                }
            }
            return np
        }
    }

    // MARK: Sprite size

    /// Change the file-level sprite size, resizing every sprite: growing pads new
    /// bottom rows with transparent pixels, shrinking crops them off.
    func setSpriteSize(_ newSize: SpriteSize) {
        guard newSize != spriteSize else { return }
        objectWillChange.send()
        let target = newSize.pixelCount
        for sprite in sprites {
            if sprite.pixels.count < target {
                sprite.pixels.append(contentsOf: [UInt8](repeating: 0, count: target - sprite.pixels.count))
            } else if sprite.pixels.count > target {
                sprite.pixels.removeLast(sprite.pixels.count - target)
            }
        }
        spriteSize = newSize
        flash("Sprite size set to \(newSize.label)")
    }

    // MARK: Sprite sheet operations

    func select(_ index: Int) {
        guard index >= 0, index < sprites.count else { return }
        activeIndex = index
    }

    func addSprite() {
        sprites.append(Sprite(name: "sprite_\(sprites.count)", size: spriteSize))
        activeIndex = sprites.count - 1
    }

    func duplicateActive() {
        let copy = active.copy(named: active.name + "_copy")
        sprites.insert(copy, at: activeIndex + 1)
        activeIndex += 1
    }

    func deleteSprite(at index: Int) {
        guard index >= 0, index < sprites.count else { return }
        if sprites.count == 1 {
            sprites = [Sprite(name: "sprite_0", size: spriteSize)]
            activeIndex = 0
            pruneActors()
            pruneAnimations()
            return
        }
        sprites.remove(at: index)
        if activeIndex >= sprites.count { activeIndex = sprites.count - 1 }
        else if index < activeIndex { activeIndex -= 1 }
        pruneActors()
        pruneAnimations()
    }

    /// Move the sprite at `from` so it lands at the `to` slot (drag-reorder).
    func move(from: Int, to: Int) {
        guard from >= 0, from < sprites.count, from != to else { return }
        let activeSprite = active
        let target = to >= from ? to + 1 : to
        sprites.move(fromOffsets: IndexSet(integer: from), toOffset: max(0, min(sprites.count, target)))
        activeIndex = sprites.firstIndex { $0 === activeSprite } ?? activeIndex
    }

    func renameActive(_ raw: String) {
        let clean = CName.sanitize(raw)
        objectWillChange.send()
        active.name = clean
    }

    // MARK: Actors

    private var actorSeq = 0

    func sprite(id: UUID) -> Sprite? { sprites.first { $0.id == id } }
    func actor(id: UUID) -> Actor? { actors.first { $0.id == id } }

    /// Resolve an actor's parts to drawable pixels + offsets (skips dangling refs).
    func resolvedParts(of actor: Actor) -> [ActorPartPixels] {
        actor.parts.compactMap { part in
            guard let s = sprite(id: part.spriteID) else { return nil }
            return ActorPartPixels(pixels: s.pixels, dx: part.dx, dy: part.dy)
        }
    }

    func addActor() {
        actors.append(Actor(name: "actor_\(actorSeq)"))
        actorSeq += 1
        activeActorIndex = actors.count - 1
    }

    func deleteActor(at index: Int) {
        guard index >= 0, index < actors.count else { return }
        actors.remove(at: index)
        if activeActorIndex >= actors.count { activeActorIndex = max(0, actors.count - 1) }
        pruneAnimations()
    }

    func renameActor(at index: Int, _ raw: String) {
        guard index >= 0, index < actors.count else { return }
        objectWillChange.send()
        actors[index].name = CName.sanitize(raw)
    }

    /// Place a sprite into an actor as a new part. Offsets default to stacking
    /// the part to the right of the actor's current width.
    func addPart(toActor ai: Int, spriteIndex si: Int) {
        guard ai >= 0, ai < actors.count, si >= 0, si < sprites.count else { return }
        objectWillChange.send()
        let existing = resolvedParts(of: actors[ai])
        let dx = existing.isEmpty ? 0 : actorBounds(existing).w
        actors[ai].parts.append(ActorPart(spriteID: sprites[si].id, dx: dx, dy: 0))
    }

    func removePart(actor ai: Int, part pi: Int) {
        guard ai >= 0, ai < actors.count, pi >= 0, pi < actors[ai].parts.count else { return }
        objectWillChange.send()
        actors[ai].parts.remove(at: pi)
    }

    func setPartOffset(actor ai: Int, part pi: Int, dx: Int, dy: Int) {
        guard ai >= 0, ai < actors.count, pi >= 0, pi < actors[ai].parts.count else { return }
        objectWillChange.send()
        actors[ai].parts[pi].dx = dx
        actors[ai].parts[pi].dy = dy
    }

    /// Drop parts that reference sprites no longer in the sheet.
    func pruneActors() {
        let ids = Set(sprites.map { $0.id })
        for actor in actors {
            actor.parts.removeAll { !ids.contains($0.spriteID) }
        }
    }

    // MARK: Animations

    private var animSeq = 0

    func addAnimation() {
        animations.append(Animation(name: "anim_\(animSeq)"))
        animSeq += 1
    }

    func deleteAnimation(at index: Int) {
        guard index >= 0, index < animations.count else { return }
        animations.remove(at: index)
    }

    func renameAnimation(at index: Int, _ raw: String) {
        guard index >= 0, index < animations.count else { return }
        objectWillChange.send()
        animations[index].name = CName.sanitize(raw)
    }

    func addFrame(toAnim ai: Int, actorIndex ci: Int, at insert: Int) {
        guard ai >= 0, ai < animations.count, ci >= 0, ci < actors.count else { return }
        objectWillChange.send()
        let frame = AnimFrame(actorID: actors[ci].id, count: 8)
        let dest = max(0, min(animations[ai].frames.count, insert))
        animations[ai].frames.insert(frame, at: dest)
    }

    func moveFrame(fromAnim fa: Int, frameIndex ff: Int, toAnim ta: Int, at insert: Int) {
        guard fa >= 0, fa < animations.count, ff >= 0, ff < animations[fa].frames.count,
              ta >= 0, ta < animations.count else { return }
        objectWillChange.send()
        let frame = animations[fa].frames.remove(at: ff)
        var dest = insert
        if fa == ta, ff < insert { dest -= 1 }
        dest = max(0, min(animations[ta].frames.count, dest))
        animations[ta].frames.insert(frame, at: dest)
    }

    func removeFrame(animIndex ai: Int, frameIndex fi: Int) {
        guard ai >= 0, ai < animations.count, fi >= 0, fi < animations[ai].frames.count else { return }
        objectWillChange.send()
        animations[ai].frames.remove(at: fi)
    }

    func setFrameCount(animIndex ai: Int, frameIndex fi: Int, _ count: Int) {
        guard ai >= 0, ai < animations.count, fi >= 0, fi < animations[ai].frames.count else { return }
        objectWillChange.send()
        animations[ai].frames[fi].count = max(1, min(255, count))
    }

    // MARK: Whole-sheet replace & status

    func replaceSheet(sprites newSprites: [Sprite], actors newActors: [Actor],
                      animations newAnimations: [Animation], size: SpriteSize) {
        spriteSize = size
        sprites = newSprites.isEmpty ? [Sprite(name: "sprite_0", size: size)] : newSprites
        actors = newActors
        animations = newAnimations
        activeIndex = 0
        activeActorIndex = 0
    }

    // MARK: File operations (driven from the File menu)

    func saveSheet() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = Self.safeFileName(sheetName) + ".json"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try SpriteSheetIO.encode(sprites: sprites, actors: actors,
                                                animations: animations, size: spriteSize)
            try data.write(to: url)
            sheetName = url.deletingPathExtension().lastPathComponent
            flash("Saved \(url.lastPathComponent)")
        } catch {
            flash("Save failed: \(error.localizedDescription)")
        }
    }

    func loadSheet() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let loaded = try SpriteSheetIO.decode(data)
            replaceSheet(sprites: loaded.sprites, actors: loaded.actors,
                         animations: loaded.animations, size: loaded.size)
            sheetName = url.deletingPathExtension().lastPathComponent
            flash("Loaded \(loaded.sprites.count) sprite\(loaded.sprites.count == 1 ? "" : "s"), \(loaded.actors.count) actor\(loaded.actors.count == 1 ? "" : "s"), \(loaded.animations.count) anim")
        } catch {
            flash("Load failed: \(error.localizedDescription)")
        }
    }

    func exportGBDK() {
        let panel = NSSavePanel()
        if let t = UTType(filenameExtension: "c") { panel.allowedContentTypes = [t] }
        panel.nameFieldStringValue = Self.safeFileName(sheetName) + ".c"
        panel.canCreateDirectories = true
        panel.message = "Choose where to write the .c file — the .h is written alongside it."
        guard panel.runModal() == .OK, let cURL = panel.url else { return }

        let base = cURL.deletingPathExtension().lastPathComponent
        let hURL = cURL.deletingPathExtension().appendingPathExtension("h")
        let (c, h) = GB.exportC(sprites: sprites, actors: actors, animations: animations,
                                size: spriteSize, base: base)
        do {
            try c.write(to: cURL, atomically: true, encoding: .utf8)
            try h.write(to: hURL, atomically: true, encoding: .utf8)
            flash("Exported \(cURL.lastPathComponent) + \(hURL.lastPathComponent)")
        } catch {
            flash("Export failed: \(error.localizedDescription)")
        }
    }

    static func safeFileName(_ s: String) -> String {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")
        let out = String(s.unicodeScalars.map { allowed.contains(Character($0)) ? Character($0) : "_" })
        return out.isEmpty ? "spritesheet" : out
    }

    /// Show a transient status message (auto-clears after a few seconds).
    func flash(_ message: String) {
        status = message
        flashToken += 1
        let token = flashToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.flashToken == token else { return }
            self.status = ""
        }
    }

    /// Drop animation frames that point at actors no longer in the sheet.
    func pruneAnimations() {
        let ids = Set(actors.map { $0.id })
        for anim in animations {
            anim.frames.removeAll { !ids.contains($0.actorID) }
        }
    }
}
