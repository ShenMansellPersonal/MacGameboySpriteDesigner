import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Single source of truth for the editor. Sprites/animations are reference
/// types, so mutating their contents won't auto-publish — every mutation goes
/// through the store, which calls `objectWillChange` so SwiftUI re-renders.
final class SpriteStore: ObservableObject {
    @Published var sprites: [Sprite]
    @Published var animations: [Animation] = []
    @Published var activeIndex: Int = 0
    @Published var currentColor: UInt8 = 3   // black
    @Published var status: String = ""
    @Published var sheetName: String = "spritesheet"

    private var flashToken = 0

    init() {
        sprites = [Sprite(name: "sprite_0")]
    }

    var active: Sprite { sprites[activeIndex] }

    // MARK: Painting

    func setPixel(_ index: Int, _ value: UInt8) {
        guard index >= 0, index < pixelCount else { return }
        guard active.pixels[index] != value else { return }
        objectWillChange.send()
        active.pixels[index] = value
    }

    // MARK: Edit operations (active sprite)

    private func mutatePixels(_ transform: ([UInt8]) -> [UInt8]) {
        objectWillChange.send()
        active.pixels = transform(active.pixels)
    }

    func clear() { mutatePixels { _ in [UInt8](repeating: 0, count: pixelCount) } }

    func fill() {
        let c = currentColor
        mutatePixels { _ in [UInt8](repeating: c, count: pixelCount) }
    }

    func flipHorizontal() {
        mutatePixels { p in
            var np = p
            for y in 0..<spriteH {
                for x in 0..<spriteW { np[y * spriteW + x] = p[y * spriteW + (spriteW - 1 - x)] }
            }
            return np
        }
    }

    func flipVertical() {
        mutatePixels { p in
            var np = p
            for y in 0..<spriteH {
                for x in 0..<spriteW { np[y * spriteW + x] = p[(spriteH - 1 - y) * spriteW + x] }
            }
            return np
        }
    }

    /// Shift all pixels by (dx, dy). Pixels pushed off an edge are dropped; the
    /// new edge comes in transparent.
    func shift(dx: Int, dy: Int) {
        mutatePixels { p in
            var np = [UInt8](repeating: 0, count: pixelCount)
            for y in 0..<spriteH {
                for x in 0..<spriteW {
                    let nx = x + dx, ny = y + dy
                    if nx >= 0, nx < spriteW, ny >= 0, ny < spriteH {
                        np[ny * spriteW + nx] = p[y * spriteW + x]
                    }
                }
            }
            return np
        }
    }

    // MARK: Sprite sheet operations

    func select(_ index: Int) {
        guard index >= 0, index < sprites.count else { return }
        activeIndex = index
    }

    func addSprite() {
        sprites.append(Sprite(name: "sprite_\(sprites.count)"))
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
            sprites = [Sprite(name: "sprite_0")]
            activeIndex = 0
            pruneAnimations()
            return
        }
        sprites.remove(at: index)
        if activeIndex >= sprites.count { activeIndex = sprites.count - 1 }
        else if index < activeIndex { activeIndex -= 1 }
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

    // MARK: Animations

    private var animSeq = 0

    func sprite(id: UUID) -> Sprite? { sprites.first { $0.id == id } }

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

    func addFrame(toAnim ai: Int, spriteIndex si: Int, at insert: Int) {
        guard ai >= 0, ai < animations.count, si >= 0, si < sprites.count else { return }
        objectWillChange.send()
        let frame = AnimFrame(spriteID: sprites[si].id, count: 8)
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

    func replaceSheet(sprites newSprites: [Sprite], animations newAnimations: [Animation]) {
        sprites = newSprites.isEmpty ? [Sprite(name: "sprite_0")] : newSprites
        animations = newAnimations
        activeIndex = 0
    }

    // MARK: File operations (driven from the File menu)

    func saveSheet() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = Self.safeFileName(sheetName) + ".json"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try SpriteSheetIO.encode(sprites: sprites, animations: animations)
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
            let (loadedSprites, loadedAnimations) = try SpriteSheetIO.decode(data)
            replaceSheet(sprites: loadedSprites, animations: loadedAnimations)
            sheetName = url.deletingPathExtension().lastPathComponent
            flash("Loaded \(loadedSprites.count) sprite\(loadedSprites.count == 1 ? "" : "s"), \(loadedAnimations.count) anim")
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
        let (c, h) = GB.exportC(sprites: sprites, animations: animations, base: base)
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

    /// Drop animation frames that point at sprites no longer in the sheet.
    func pruneAnimations() {
        let ids = Set(sprites.map { $0.id })
        for anim in animations {
            anim.frames.removeAll { !ids.contains($0.spriteID) }
        }
    }
}
