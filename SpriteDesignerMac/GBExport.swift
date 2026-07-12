import Foundation

// MARK: - Game Boy tile encoding
//
// Sprites are 8 pixels wide and 8 or 16 tall, so each sprite is one (8×8) or two
// (8×16) tiles, emitted top-to-bottom. In 8×16 OBJ mode the hardware draws a
// tile pair from a single even tile index, so one actor "part" maps to one OBJ.
//
// Each 8×8 tile is 16 bytes, planar 2bpp: per 8-pixel row two bytes — byte 0 is
// the low bitplane, byte 1 the high bitplane; the leftmost pixel is bit 7.

enum GB {
    /// Encode one 8×8 tile (rows originY..<originY+8) to 16 bytes.
    static func encodeTile(_ p: [UInt8], originY oy: Int) -> [UInt8] {
        var bytes = [UInt8]()
        bytes.reserveCapacity(16)
        for ty in 0..<8 {
            var lo = 0, hi = 0
            for tx in 0..<8 {
                let v = Int(p[(oy + ty) * spriteW + tx])
                let bit = 7 - tx
                lo |= (v & 1) << bit
                hi |= ((v >> 1) & 1) << bit
            }
            bytes.append(UInt8(lo))
            bytes.append(UInt8(hi))
        }
        return bytes
    }

    /// Encode a full sprite to its tiles (top-to-bottom), 16 bytes each.
    static func encodeSprite(_ sprite: Sprite, size: SpriteSize) -> [UInt8] {
        var out = [UInt8]()
        out.reserveCapacity(size.tileCount * 16)
        for t in 0..<size.tileCount {
            out.append(contentsOf: encodeTile(sprite.pixels, originY: t * 8))
        }
        return out
    }

    private static func hex(_ b: UInt8) -> String { String(format: "0x%02X", b) }

    /// Build the GBDK `.c` and `.h` text: tile data, per-sprite first-tile macros,
    /// per-actor `{tile,dx,dy}` part tables with a lookup table, and one
    /// `anim_frame_t` array per animation referencing actors, terminated by
    /// `{ 255, 255 }`.
    static func exportC(sprites: [Sprite], actors: [Actor], animations: [Animation],
                        size: SpriteSize, base rawBase: String) -> (c: String, h: String) {
        var base = CName.cIdent(rawBase)
        if base.isEmpty { base = "spritesheet" }
        let upper = base.uppercased()
        let tilesPer = size.tileCount
        let totalTiles = sprites.count * tilesPer
        let byteCount = totalTiles * 16

        // Tile data, grouped per sprite.
        var body = ""
        for (si, sp) in sprites.enumerated() {
            body += "  /* sprite \(si): \"\(sp.name)\"  (tiles \(si * tilesPer)..\(si * tilesPer + tilesPer - 1)) */\n"
            for t in 0..<tilesPer {
                let line = encodeTile(sp.pixels, originY: t * 8).map(hex).joined(separator: ",")
                let tag = tilesPer == 1 ? "" : (t == 0 ? "  /* top */" : "  /* bottom */")
                body += "  \(line),\(tag)\n"
            }
        }

        // Per-sprite first-tile #defines (deduped) + a sprite->macro map.
        var defs = ""
        var usedNames = Set<String>()
        var spriteMacro = [UUID: String]()
        for (si, sp) in sprites.enumerated() {
            let id = "sprtile_" + CName.cIdent(sp.name)
            var dedup = id, k = 2
            while usedNames.contains(dedup) { dedup = id + "_\(k)"; k += 1 }
            usedNames.insert(dedup)
            spriteMacro[sp.id] = dedup
            defs += "#define \(dedup) (\(si * tilesPer))\n"
        }

        // Actors as GBDK metasprites: each part is a METASPR_ITEM(dy, dx, tile,
        // prop). A lookup table lets animations resolve an actor index to its
        // metasprite so it can be passed straight to move_metasprite().
        var actorArrays = ""
        var actorExterns = ""
        var actorDefs = ""
        var usedActor = Set<String>()
        var actorTableNames: [String] = []
        for (ci, actor) in actors.enumerated() {
            var name = CName.cIdent(actor.name)
            if name.isEmpty { name = "actor_\(ci)" }
            var dedup = name, k = 2
            while usedActor.contains(dedup) { dedup = name + "_\(k)"; k += 1 }
            usedActor.insert(dedup)
            let arrName = "\(base)_metasprite_\(dedup)"
            actorTableNames.append(arrName)
            actorDefs += "#define spract_\(dedup) (\(ci))\n"

            // move_metasprite accumulates position (x += dx; y += dy), so each
            // part's dx/dy is the signed delta from the previous part's position.
            // The first part is the origin (0, 0).
            actorArrays += "const metasprite_t \(arrName)[] = {\n"
            var prevX = 0, prevY = 0, emitted = 0
            for p in actor.parts {
                guard let macro = spriteMacro[p.spriteID] else { continue }
                let dx = emitted == 0 ? 0 : p.dx - prevX
                let dy = emitted == 0 ? 0 : p.dy - prevY
                // metasprite_t field order is dy, dx, dtile, prop.
                actorArrays += "  METASPR_ITEM(\(dy), \(dx), \(macro), 0),\n"
                prevX = p.dx; prevY = p.dy; emitted += 1
            }
            actorArrays += "  METASPR_TERM\n};\n\n"
            actorExterns += "extern const metasprite_t \(arrName)[];\n"
        }

        // Animation frame tables.
        var animArrays = ""
        var animExterns = ""
        var usedAnim = Set<String>()
        let actorIndex = Dictionary(uniqueKeysWithValues: actors.enumerated().map { ($1.id, $0) })
        for (idx, anim) in animations.enumerated() {
            var name = CName.cIdent(anim.name)
            if name.isEmpty { name = "anim_\(idx)" }
            var dedup = name, k = 2
            while usedAnim.contains(dedup) { dedup = name + "_\(k)"; k += 1 }
            usedAnim.insert(dedup)
            animArrays += "const anim_frame_t \(dedup)[] = {\n"
            for f in anim.frames {
                guard let ai = actorIndex[f.actorID] else { continue }
                animArrays += "  { \(ai), \(f.count) },\n"
            }
            animArrays += "  { 255, 255 }\n};\n\n"
            animExterns += "extern const anim_frame_t \(dedup)[];\n"
        }

        // .c
        var c = ""
        c += "/* \(base).c - generated by 2bpp Sprite Designer (macOS) */\n"
        c += "/* \(sprites.count) sprite(s), 8x\(size.height), 2bpp planar (GBDK / DMG format). */\n"
        c += "/* \(tilesPer) tile(s) per sprite, emitted top-to-bottom. */\n"
        c += "/* Source palette index: 0=transparent, 1=white, 2=grey, 3=black. */\n"
        c += "/* Sprite color 0 is transparent on hardware; set OBP0 so 1->white, 2->grey, 3->black. */\n\n"
        c += "#include \"\(base).h\"\n\n"
        c += "const unsigned char \(base)_tiles[\(byteCount)] = {\n\(body)};\n"
        if !actors.isEmpty {
            c += "\n/* ---- Actor metasprites (pass to move_metasprite / move_metasprite_ex) ---- */\n\n"
            c += actorArrays
            c += "/* Metasprite lookup, indexed by spract_* (and by anim_frame_t.actor). */\n"
            c += "const metasprite_t * const \(base)_metasprites[\(max(actors.count, 1))] = {\n"
            for n in actorTableNames { c += "  \(n),\n" }
            c += "};\n"
        }
        if !animations.isEmpty {
            c += "\n/* ---- Animations: {actor, frames @ 60fps}, terminated by {255,255} ---- */\n\n"
            c += animArrays
        }

        // .h
        var h = ""
        h += "/* \(base).h - generated by 2bpp Sprite Designer (macOS) */\n"
        h += "#ifndef \(upper)_H\n"
        h += "#define \(upper)_H\n\n"
        h += "#include <gbdk/metasprites.h>   /* metasprite_t, METASPR_ITEM, move_metasprite */\n\n"
        h += "#define \(upper)_SPRITE_COUNT \(sprites.count)\n"
        h += "#define \(upper)_TILE_COUNT   \(totalTiles)   /* \(tilesPer) tile(s) per 8x\(size.height) sprite */\n\n"
        h += "/* First tile index of each sprite (use with set_sprite_data / set_sprite_tile). */\n"
        h += defs
        h += "\nextern const unsigned char \(base)_tiles[\(byteCount)];\n"

        if !actors.isEmpty {
            h += "\n/* Actors are GBDK metasprites. Load the tiles, set OBJ size, then per actor: */\n"
            if size == .s8x16 { h += "/*   SPRITES_8x16;  (this sheet is 8x16) */\n" }
            h += "/*   set_sprite_data(0, \(upper)_TILE_COUNT, \(base)_tiles); */\n"
            h += "/*   move_metasprite(\(base)_metasprites[actor], 0, base_sprite, x, y); */\n"
            h += "/* base_tile (arg 2) is where the tiles were loaded; it is added to each .dtile. */\n"
            h += "#define \(upper)_ACTOR_COUNT \(actors.count)\n"
            h += actorDefs
            h += actorExterns
            h += "extern const metasprite_t * const \(base)_metasprites[\(actors.count)];\n"
        }
        if !animations.isEmpty {
            h += "\n/* Animation frame: .actor = a spract_* index into \(base)_metasprites, .count = frames @ 60fps. */\n"
            h += "/* Each table ends with { 255, 255 }. */\n"
            h += "typedef struct { unsigned char actor; unsigned char count; } anim_frame_t;\n\n"
            h += "#define \(upper)_ANIM_COUNT \(animations.count)\n"
            h += animExterns
        }
        h += "\n#endif /* \(upper)_H */\n"

        return (c, h)
    }
}
