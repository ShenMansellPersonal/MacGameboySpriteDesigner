import SwiftUI

// MARK: - Palette

enum Palette {
    static let labels = ["Transparent", "White", "Grey", "Black"]

    /// Opaque colour for an index, or nil for transparent (index 0).
    static func color(_ i: Int) -> Color? {
        switch i {
        case 1: return .white
        case 2: return Color(red: 139/255, green: 139/255, blue: 139/255)  // #8b8b8b
        case 3: return .black
        default: return nil
        }
    }

    static let checkerA = Color(red: 0x4a/255, green: 0x4d/255, blue: 0x5a/255)
    static let checkerB = Color(red: 0x3a/255, green: 0x3d/255, blue: 0x48/255)
    static let border   = Color(red: 0x3d/255, green: 0x40/255, blue: 0x4d/255)
    static let panel    = Color(red: 0x2a/255, green: 0x2c/255, blue: 0x36/255)
    static let tileBG   = Color(red: 0x21/255, green: 0x23/255, blue: 0x2c/255)
    static let dropHint = Color(red: 0x8b/255, green: 1.0,       blue: 0xb0/255)
}

// MARK: - Shared drawing helpers (used by the editor, thumbnails and previews)

/// Fill `size` with a two-tone checkerboard to represent transparency. `squares`
/// sets the square size relative to the width; rows are tiled to fill the height
/// so non-square (e.g. 8×16) areas are fully covered.
func drawChecker(_ ctx: GraphicsContext, _ size: CGSize, squares: Int) {
    let s = size.width / CGFloat(max(1, squares))
    let cols = squares
    let rows = Int(ceil(size.height / s))
    for gy in 0..<rows {
        for gx in 0..<cols {
            let col = (gx + gy) % 2 == 0 ? Palette.checkerA : Palette.checkerB
            ctx.fill(Path(CGRect(x: CGFloat(gx) * s, y: CGFloat(gy) * s,
                                 width: s + 0.5, height: s + 0.5)), with: .color(col))
        }
    }
}

/// Draw the opaque pixels of a sprite (transparent pixels left untouched). The
/// grid is `spriteW` wide; height is derived from the pixel count. `cellSize`
/// forces a fixed pixel size (used to composite parts of an actor at the same
/// scale); when nil the drawing fills `size`.
func drawSpritePixels(_ pixels: [UInt8], _ ctx: GraphicsContext, _ size: CGSize,
                      origin: CGPoint = .zero, cellSize: CGSize? = nil) {
    guard !pixels.isEmpty else { return }
    let h = pixels.count / spriteW
    guard h > 0 else { return }
    let cw = cellSize?.width  ?? size.width / CGFloat(spriteW)
    let ch = cellSize?.height ?? size.height / CGFloat(h)
    for y in 0..<h {
        for x in 0..<spriteW {
            let v = Int(pixels[y * spriteW + x])
            guard v != 0, let col = Palette.color(v) else { continue }
            ctx.fill(Path(CGRect(x: origin.x + CGFloat(x) * cw, y: origin.y + CGFloat(y) * ch,
                                 width: cw + 0.5, height: ch + 0.5)), with: .color(col))
        }
    }
}

/// A reusable view that renders a single sprite (checker + pixels), preserving
/// the sprite's aspect ratio so 8×16 sprites aren't squished in square frames.
struct SpriteCanvas: View {
    let pixels: [UInt8]
    var checkerSquares: Int = 8

    private var aspect: CGFloat {
        let h = max(1, pixels.count / spriteW)
        return CGFloat(spriteW) / CGFloat(h)
    }

    var body: some View {
        Canvas { ctx, size in
            drawChecker(ctx, size, squares: checkerSquares)
            drawSpritePixels(pixels, ctx, size)
        }
        .aspectRatio(aspect, contentMode: .fit)
    }
}

// MARK: - Actor rendering

/// One resolved part of an actor: its sprite pixels and pixel offset.
struct ActorPartPixels {
    let pixels: [UInt8]
    let dx: Int
    let dy: Int
}

/// Bounding box (in sprite pixels) that contains every part of an actor.
/// Returns at least an 8×8 area so an empty actor still renders a tile.
func actorBounds(_ parts: [ActorPartPixels]) -> (w: Int, h: Int) {
    var w = spriteW, h = 8
    for p in parts {
        w = max(w, p.dx + spriteW)
        h = max(h, p.dy + p.pixels.count / spriteW)
    }
    return (w, h)
}

/// Composite an actor's parts into `size`, preserving aspect and centering. Uses
/// one square cell so parts line up regardless of the frame's aspect ratio.
func drawActor(_ parts: [ActorPartPixels], _ ctx: GraphicsContext, _ size: CGSize) {
    let (bw, bh) = actorBounds(parts)
    let cell = min(size.width / CGFloat(bw), size.height / CGFloat(bh))
    let ox = (size.width  - cell * CGFloat(bw)) / 2
    let oy = (size.height - cell * CGFloat(bh)) / 2
    let sq = CGSize(width: cell, height: cell)
    for p in parts {
        let origin = CGPoint(x: ox + CGFloat(p.dx) * cell, y: oy + CGFloat(p.dy) * cell)
        drawSpritePixels(p.pixels, ctx, size, origin: origin, cellSize: sq)
    }
}

/// Renders an actor: checker background then each part composited at its offset.
struct ActorCanvas: View {
    let parts: [ActorPartPixels]
    var checkerSquares: Int = 8

    var body: some View {
        Canvas { ctx, size in
            drawChecker(ctx, size, squares: checkerSquares)
            drawActor(parts, ctx, size)
        }
        .aspectRatio(aspect, contentMode: .fit)
    }

    private var aspect: CGFloat {
        let (bw, bh) = actorBounds(parts)
        return CGFloat(bw) / CGFloat(bh)
    }
}

// MARK: - Mouse tracking surface
//
// SwiftUI has no right-button drag gesture, so the editing surface is backed by
// a tiny flipped NSView that reports left (paint) and right (erase) press/drag
// events in top-left coordinates.

struct PaintSurface: NSViewRepresentable {
    /// (point in view coords, isErase)
    var onDraw: (CGPoint, Bool) -> Void

    func makeNSView(context: Context) -> TrackingView {
        let v = TrackingView()
        v.onDraw = onDraw
        return v
    }

    func updateNSView(_ nsView: TrackingView, context: Context) {
        nsView.onDraw = onDraw
    }

    final class TrackingView: NSView {
        var onDraw: ((CGPoint, Bool) -> Void)?

        override var isFlipped: Bool { true }   // top-left origin, matching SwiftUI
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with e: NSEvent)        { report(e, erase: false) }
        override func mouseDragged(with e: NSEvent)     { report(e, erase: false) }
        override func rightMouseDown(with e: NSEvent)   { report(e, erase: true) }
        override func rightMouseDragged(with e: NSEvent){ report(e, erase: true) }

        private func report(_ e: NSEvent, erase: Bool) {
            onDraw?(convert(e.locationInWindow, from: nil), erase)
        }
    }
}
