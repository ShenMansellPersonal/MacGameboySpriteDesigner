import Foundation

// MARK: - JSON codec
//
// On-disk format is identical to the web designer so sheets are interchangeable:
//
// {
//   "format": "2bpp-sprite-sheet", "version": 3,
//   "width": 16, "height": 16, "bpp": 2,
//   "palette": ["transparent","white","grey","black"],
//   "sprites":    [ { "name": "...", "pixels": [256 ints 0-3] } ],
//   "animations": [ { "name": "...", "frames": [ { "sprite": <index>, "count": <n> } ] } ]
// }
//
// Frames reference sprites by array index on disk; in memory they reference by UUID.

enum SpriteSheetIO {

    static let formatTag = "2bpp-sprite-sheet"
    static let formatVersion = 3

    enum IOError: LocalizedError {
        case badPixels(spriteIndex: Int)
        case noSprites

        var errorDescription: String? {
            switch self {
            case .badPixels(let i): return "Sprite \(i) has invalid pixel data (need \(pixelCount) values 0–3)."
            case .noSprites:        return "File contains no valid 16×16 sprites."
            }
        }
    }

    // Codable DTOs mirroring the JSON shape.
    private struct SheetDTO: Codable {
        var format: String?
        var version: Int?
        var width: Int?
        var height: Int?
        var bpp: Int?
        var palette: [String]?
        var sprites: [SpriteDTO]?
        var animations: [AnimationDTO]?
        // legacy single-sprite file fields
        var pixels: [Int]?
        var name: String?
    }
    private struct SpriteDTO: Codable { var name: String?; var pixels: [Int] }
    private struct AnimationDTO: Codable { var name: String?; var frames: [FrameDTO]? }
    private struct FrameDTO: Codable { var sprite: Int; var count: Int }

    // MARK: Encode

    static func encode(sprites: [Sprite], animations: [Animation]) throws -> Data {
        let indexOf = Dictionary(uniqueKeysWithValues: sprites.enumerated().map { ($1.id, $0) })

        let dto = SheetDTO(
            format: formatTag,
            version: formatVersion,
            width: spriteW, height: spriteH, bpp: 2,
            palette: paletteNames,
            sprites: sprites.map { SpriteDTO(name: $0.name, pixels: $0.pixels.map(Int.init)) },
            animations: animations.map { anim in
                AnimationDTO(
                    name: anim.name,
                    frames: anim.frames.compactMap { f in
                        guard let idx = indexOf[f.spriteID] else { return nil }
                        return FrameDTO(sprite: idx, count: f.count)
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

    static func decode(_ data: Data) throws -> (sprites: [Sprite], animations: [Animation]) {
        let dto = try JSONDecoder().decode(SheetDTO.self, from: data)

        var sprites: [Sprite] = []

        if let dtoSprites = dto.sprites, !dtoSprites.isEmpty {
            for (i, s) in dtoSprites.enumerated() {
                guard let px = validatedPixels(s.pixels) else { throw IOError.badPixels(spriteIndex: i) }
                sprites.append(Sprite(name: s.name ?? "sprite_\(i)", pixels: px))
            }
        } else if let legacy = dto.pixels, let px = validatedPixels(legacy) {
            sprites.append(Sprite(name: dto.name ?? "sprite_0", pixels: px))
        }

        guard !sprites.isEmpty else { throw IOError.noSprites }

        var animations: [Animation] = []
        if let dtoAnims = dto.animations {
            for (ai, a) in dtoAnims.enumerated() {
                let frames: [AnimFrame] = (a.frames ?? []).compactMap { f in
                    guard f.sprite >= 0 && f.sprite < sprites.count else { return nil }
                    let count = max(1, min(255, f.count))
                    return AnimFrame(spriteID: sprites[f.sprite].id, count: count)
                }
                let name = CName.sanitize(a.name ?? "anim_\(ai)")
                animations.append(Animation(name: name.isEmpty ? "anim_\(ai)" : name, frames: frames))
            }
        }

        return (sprites, animations)
    }

    private static func validatedPixels(_ ints: [Int]) -> [UInt8]? {
        guard ints.count == pixelCount else { return nil }
        var out = [UInt8](); out.reserveCapacity(pixelCount)
        for v in ints {
            guard v >= 0 && v <= 3 else { return nil }
            out.append(UInt8(v))
        }
        return out
    }
}
