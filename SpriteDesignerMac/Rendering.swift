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

/// Fill `size` with a two-tone checkerboard to represent transparency.
func drawChecker(_ ctx: GraphicsContext, _ size: CGSize, squares: Int) {
    let s = size.width / CGFloat(squares)
    for gy in 0..<squares {
        for gx in 0..<squares {
            let col = (gx + gy) % 2 == 0 ? Palette.checkerA : Palette.checkerB
            ctx.fill(Path(CGRect(x: CGFloat(gx) * s, y: CGFloat(gy) * s,
                                 width: s + 0.5, height: s + 0.5)), with: .color(col))
        }
    }
}

/// Draw the opaque pixels of a 16×16 sprite (transparent pixels left untouched).
func drawSpritePixels(_ pixels: [UInt8], _ ctx: GraphicsContext, _ size: CGSize) {
    let cw = size.width / CGFloat(spriteW)
    let ch = size.height / CGFloat(spriteH)
    for y in 0..<spriteH {
        for x in 0..<spriteW {
            let v = Int(pixels[y * spriteW + x])
            guard v != 0, let col = Palette.color(v) else { continue }
            ctx.fill(Path(CGRect(x: CGFloat(x) * cw, y: CGFloat(y) * ch,
                                 width: cw + 0.5, height: ch + 0.5)), with: .color(col))
        }
    }
}

/// A reusable view that renders a sprite (checker + pixels). Used for thumbnails
/// and previews in later steps.
struct SpriteCanvas: View {
    let pixels: [UInt8]
    var checkerSquares: Int = 8

    var body: some View {
        Canvas { ctx, size in
            drawChecker(ctx, size, squares: checkerSquares)
            drawSpritePixels(pixels, ctx, size)
        }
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
