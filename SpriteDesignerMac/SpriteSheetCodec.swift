import Foundation

// MARK: - JSON codec
//
// On-disk format (version 4):
//
// {
//   "format": "2bpp-sprite-sheet", "version": 4,
//   "spriteWidth": 8, "spriteHeight": 16, "bpp": 2,
//   "palette": ["transparent","white","grey","black"],
//   "sprites":    [ { "name": "...", "pixels": [N ints 0-3] } ],
//   "actors":     [ { "name": "...", "parts":  [ { "sprite": <index>, "dx": 0, "dy": 0 } ] } ],
//   "animations": [ { "name": "...", "frames": [ { "actor": <index>,  "count": <n> } ] } ]
// }
//
// Actors reference sprites by array index; animation frames reference actors by
// array index. In memory both are held by UUID.
//
// Legacy version-3 files (16×16 sprites, sprite-referencing animations) are
// auto-converted on load: each 16×16 sprite -> two 8×16 sprites (left/right) and
// one actor composing them; animation frames are re-pointed at the matching actor.

enum SpriteSheetIO {

    static let formatTag = "2bpp-sprite-sheet"
    static let formatVersion = 4

    enum IOError: LocalizedError {
        case badPixels(spriteIndex: Int)
        case noSprites

        var errorDescription: String? {
            switch self {
            case .badPixels(let i): return "Sprite \(i) has invalid pixel data."
            case .noSprites:        return "File contains no valid sprites."
            }
        }
    }

    // Codable DTOs mirroring the JSON shape.
    private struct SheetDTO: Codable {
        var format: String?
        var version: Int?
        var width: Int?          // legacy v3
        var height: Int?         // legacy v3
        var spriteWidth: Int?    // v4
        var spriteHeight: Int?   // v4
        var bpp: Int?
        var palette: [String]?
        var sprites: [SpriteDTO]?
        var actors: [ActorDTO]?
        var animations: [AnimationDTO]?
        // legacy single-sprite file fields
        var pixels: [Int]?
        var name: String?
    }
    private struct SpriteDTO: Codable { var name: String?; var pixels: [Int] }
    private struct ActorDTO: Codable { var name: String?; var parts: [PartDTO]? }
    private struct PartDTO: Codable { var sprite: Int; var dx: Int; var dy: Int }
    private struct AnimationDTO: Codable { var name: String?; var frames: [FrameDTO]? }
    // `actor` is the v4 field; `sprite` is the legacy v3 field (converted on load).
    private struct FrameDTO: Codable { var actor: Int?; var sprite: Int?; var count: Int }

    // MARK: Encode

    static func encode(sprites: [Sprite], actors: [Actor], animations: [Animation],
                       size: SpriteSize) throws -> Data {
        let spriteIndex = Dictionary(uniqueKeysWithValues: sprites.enumerated().map { ($1.id, $0) })
        let actorIndex  = Dictionary(uniqueKeysWithValues: actors.enumerated().map { ($1.id, $0) })

        let dto = SheetDTO(
            format: formatTag,
            version: formatVersion,
            width: nil, height: nil,
            spriteWidth: spriteW, spriteHeight: size.height, bpp: 2,
            palette: paletteNames,
            sprites: sprites.map { SpriteDTO(name: $0.name, pixels: $0.pixels.map(Int.init)) },
            actors: actors.map { actor in
                ActorDTO(
                    name: actor.name,
                    parts: actor.parts.compactMap { p in
                        guard let idx = spriteIndex[p.spriteID] else { return nil }
                        return PartDTO(sprite: idx, dx: p.dx, dy: p.dy)
                    }
                )
            },
            animations: animations.map { anim in
                AnimationDTO(
                    name: anim.name,
                    frames: anim.frames.compactMap { f in
                        guard let idx = actorIndex[f.actorID] else { return nil }
                        return FrameDTO(actor: idx, sprite: nil, count: f.count)
                    }
                )
            },
            pixels: nil, name: nil
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        return try encoder.encode(dto)
    }

    // MARK: Decode

    static func decode(_ data: Data) throws
        -> (sprites: [Sprite], actors: [Actor], animations: [Animation], size: SpriteSize) {
        let dto = try JSONDecoder().decode(SheetDTO.self, from: data)

        // Legacy files have no actors and a 16-px height (or a bare single-sprite
        // file). Route them through the converter so old sheets keep working.
        let isLegacy = (dto.version ?? 0) < 4 || dto.actors == nil
        if isLegacy {
            return try convertLegacy16(dto)
        }

        let size: SpriteSize = (dto.spriteHeight == 8) ? .s8x8 : .s8x16

        var sprites: [Sprite] = []
        if let dtoSprites = dto.sprites, !dtoSprites.isEmpty {
            for (i, s) in dtoSprites.enumerated() {
                guard let px = validatedPixels(s.pixels, expected: size.pixelCount) else {
                    throw IOError.badPixels(spriteIndex: i)
                }
                sprites.append(Sprite(name: s.name ?? "sprite_\(i)", pixels: px))
            }
        }
        guard !sprites.isEmpty else { throw IOError.noSprites }

        var actors: [Actor] = []
        for (ai, a) in (dto.actors ?? []).enumerated() {
            let parts: [ActorPart] = (a.parts ?? []).compactMap { p in
                guard p.sprite >= 0, p.sprite < sprites.count else { return nil }
                return ActorPart(spriteID: sprites[p.sprite].id, dx: p.dx, dy: p.dy)
            }
            let name = CName.sanitize(a.name ?? "actor_\(ai)")
            actors.append(Actor(name: name.isEmpty ? "actor_\(ai)" : name, parts: parts))
        }

        let animations = decodeAnimations(dto.animations, actors: actors)
        return (sprites, actors, animations, size)
    }

    // MARK: Legacy v3 -> v4 conversion
    //
    // Each 16×16 sprite becomes two 8×16 sprites (`<name>_L`, `<name>_R`) plus an
    // actor `<name>` placing them at (0,0) and (8,0). Animation frames that
    // referenced sprite index i are re-pointed at actor index i (one actor per
    // original sprite). Callable directly as the "convert" entry point.

    private static func convertLegacy16(_ dto: SheetDTO) throws
        -> (sprites: [Sprite], actors: [Actor], animations: [Animation], size: SpriteSize) {

        // Gather the legacy 16×16 sprite pixel arrays.
        var legacy: [(name: String, pixels: [Int])] = []
        if let dtoSprites = dto.sprites, !dtoSprites.isEmpty {
            for (i, s) in dtoSprites.enumerated() {
                legacy.append((s.name ?? "sprite_\(i)", s.pixels))
            }
        } else if let px = dto.pixels {
            legacy.append((dto.name ?? "sprite_0", px))
        }
        guard !legacy.isEmpty else { throw IOError.noSprites }

        let oldW = dto.width ?? 16
        let oldH = dto.height ?? 16

        var sprites: [Sprite] = []
        var actors: [Actor] = []

        for (i, entry) in legacy.enumerated() {
            guard entry.pixels.count == oldW * oldH else { throw IOError.badPixels(spriteIndex: i) }
            let mid = oldW / 2   // 8

            // Left half: columns 0..<mid.  Right half: columns mid..<oldW.
            var left = [Int](); left.reserveCapacity(mid * oldH)
            var right = [Int](); right.reserveCapacity((oldW - mid) * oldH)
            for y in 0..<oldH {
                for x in 0..<mid       { left.append(entry.pixels[y * oldW + x]) }
                for x in mid..<oldW    { right.append(entry.pixels[y * oldW + x]) }
            }
            guard let lpx = validatedPixels(left, expected: SpriteSize.s8x16.pixelCount),
                  let rpx = validatedPixels(right, expected: SpriteSize.s8x16.pixelCount) else {
                throw IOError.badPixels(spriteIndex: i)
            }

            let baseName = CName.sanitize(entry.name)
            let base = baseName.isEmpty ? "sprite_\(i)" : baseName
            let lSprite = Sprite(name: base + "_L", pixels: lpx)
            let rSprite = Sprite(name: base + "_R", pixels: rpx)
            sprites.append(lSprite)
            sprites.append(rSprite)

            actors.append(Actor(name: base, parts: [
                ActorPart(spriteID: lSprite.id, dx: 0,   dy: 0),
                ActorPart(spriteID: rSprite.id, dx: mid, dy: 0),
            ]))
        }

        // Animations: old frame.sprite index -> actor index (same ordering).
        var animations: [Animation] = []
        for (ai, a) in (dto.animations ?? []).enumerated() {
            let frames: [AnimFrame] = (a.frames ?? []).compactMap { f in
                guard let si = f.sprite ?? f.actor, si >= 0, si < actors.count else { return nil }
                return AnimFrame(actorID: actors[si].id, count: max(1, min(255, f.count)))
            }
            let name = CName.sanitize(a.name ?? "anim_\(ai)")
            animations.append(Animation(name: name.isEmpty ? "anim_\(ai)" : name, frames: frames))
        }

        return (sprites, actors, animations, .s8x16)
    }

    // MARK: Helpers

    private static func decodeAnimations(_ dtos: [AnimationDTO]?, actors: [Actor]) -> [Animation] {
        var animations: [Animation] = []
        for (ai, a) in (dtos ?? []).enumerated() {
            let frames: [AnimFrame] = (a.frames ?? []).compactMap { f in
                guard let idx = f.actor, idx >= 0, idx < actors.count else { return nil }
                return AnimFrame(actorID: actors[idx].id, count: max(1, min(255, f.count)))
            }
            let name = CName.sanitize(a.name ?? "anim_\(ai)")
            animations.append(Animation(name: name.isEmpty ? "anim_\(ai)" : name, frames: frames))
        }
        return animations
    }

    private static func validatedPixels(_ ints: [Int], expected: Int) -> [UInt8]? {
        guard ints.count == expected else { return nil }
        var out = [UInt8](); out.reserveCapacity(expected)
        for v in ints {
            guard v >= 0 && v <= 3 else { return nil }
            out.append(UInt8(v))
        }
        return out
    }
}
