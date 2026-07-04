import Foundation

// MARK: - Utilities

extension Collection {
    /// Bounds-checked subscript: returns nil instead of trapping.
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Constants

let spriteW = 16
let spriteH = 16
let pixelCount = spriteW * spriteH   // 256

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
    var pixels: [UInt8]   // count == pixelCount, each value 0...3

    init(name: String, pixels: [UInt8]? = nil) {
        self.name = name
        self.pixels = pixels ?? [UInt8](repeating: 0, count: pixelCount)
    }

    func copy(named newName: String) -> Sprite {
        Sprite(name: newName, pixels: pixels)
    }
}

struct AnimFrame: Identifiable {
    let id = UUID()
    var spriteID: UUID
    var count: Int   // frames shown @ 60 fps, 1...255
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
