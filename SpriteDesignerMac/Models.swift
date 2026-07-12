import Foundation

// MARK: - Utilities

extension Collection {
    /// Bounds-checked subscript: returns nil instead of trapping.
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Constants

/// Sprites are always 8 pixels wide (a Game Boy tile column). Height is chosen
/// per file via `SpriteSize`; derive a sprite's height from its pixel count.
let spriteW = 8

/// File-level sprite size. Width is fixed at 8; height is 8 or 16 — mirroring
/// the Game Boy's global 8×8 / 8×16 OBJ-size flag.
enum SpriteSize: Int, CaseIterable, Identifiable {
    case s8x8 = 8
    case s8x16 = 16

    var id: Int { rawValue }
    var height: Int { rawValue }
    var pixelCount: Int { spriteW * height }
    var label: String { "8×\(height)" }
    /// Tiles emitted per sprite on export (one 8×8 tile per 8 rows).
    var tileCount: Int { height / 8 }
}

/// Palette indices stored per pixel (2 bits per pixel -> 0...3).
/// 0 = transparent, 1 = white, 2 = grey, 3 = black.
let paletteNames = ["transparent", "white", "grey", "black"]

// MARK: - Model types
//
// Sprites and Animations are reference types so the rest of the app can refer
// to them by identity (mirrors how the web version holds object references).
// JSON serialization converts those references to/from array indices.

final class Sprite: Identifiable {
    let id = UUID()
    var name: String
    var pixels: [UInt8]   // count == spriteW * height, each value 0...3

    /// Height is derived from the pixel count since width is fixed at 8.
    var height: Int { pixels.count / spriteW }

    init(name: String, pixels: [UInt8]? = nil, size: SpriteSize = .s8x16) {
        self.name = name
        self.pixels = pixels ?? [UInt8](repeating: 0, count: size.pixelCount)
    }

    func copy(named newName: String) -> Sprite {
        Sprite(name: newName, pixels: pixels)
    }
}

/// One placed sprite within an actor: a sprite reference plus a pixel offset
/// from the actor's top-left corner.
struct ActorPart: Identifiable {
    let id = UUID()
    var spriteID: UUID
    var dx: Int
    var dy: Int
}

/// A composite of several sprites at fixed offsets — e.g. a 16×16 character
/// built from two 8×16 sprites at (0,0) and (8,0). Animations reference actors.
final class Actor: Identifiable {
    let id = UUID()
    var name: String
    var parts: [ActorPart]

    init(name: String, parts: [ActorPart] = []) {
        self.name = name
        self.parts = parts
    }
}

struct AnimFrame: Identifiable {
    let id = UUID()
    var actorID: UUID
    var count: Int   // frames shown @ 60 fps, 1...255 (one byte)
}

final class Animation: Identifiable {
    let id = UUID()
    var name: String
    var frames: [AnimFrame]

    init(name: String, frames: [AnimFrame] = []) {
        self.name = name
        self.frames = frames
    }
}

// MARK: - C identifier sanitisation
//
// Sprite and animation names must be valid C `#define` / identifier names so
// they can be emitted directly into the exported header. Matches the web rules:
// '-' becomes '_', other invalid characters are dropped, leading digits removed.

enum CName {
    private static let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_")

    static func sanitize(_ s: String) -> String {
        let mapped = s.replacingOccurrences(of: "-", with: "_")
        var out = String(mapped.unicodeScalars.filter { allowed.contains(Character($0)) })
        while let first = out.first, first.isNumber {
            out.removeFirst()
        }
        return out
    }

    /// Like `sanitize`, but invalid characters become '_' and a leading digit /
    /// empty result is prefixed with '_' (matches the web exporter's cIdent, so
    /// the generated identifiers are byte-identical).
    static func cIdent(_ s: String) -> String {
        var id = String(s.unicodeScalars.map { allowed.contains(Character($0)) ? Character($0) : "_" })
        if id.isEmpty || (id.first?.isNumber ?? false) { id = "_" + id }
        return id
    }
}
