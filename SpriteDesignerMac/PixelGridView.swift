import SwiftUI

struct PixelGridView: View {
    @EnvironmentObject var store: SpriteStore

    let cell: CGFloat = 26
    private var spriteH: Int { store.spriteSize.height }
    private var width: CGFloat { cell * CGFloat(spriteW) }
    private var height: CGFloat { cell * CGFloat(spriteH) }

    var body: some View {
        let pixels = store.active.pixels   // observed; body re-runs on change
        let h = spriteH

        ZStack {
            Canvas { ctx, size in
                drawChecker(ctx, size, squares: spriteW * 2)
                drawSpritePixels(pixels, ctx, size)
                drawGridLines(ctx, size, rows: h)
            }
            PaintSurface { point, erase in
                let x = Int(point.x / cell)
                let y = Int(point.y / cell)
                guard x >= 0, x < spriteW, y >= 0, y < h else { return }
                store.setPixel(y * spriteW + x, erase ? 0 : store.currentColor)
            }
        }
        .frame(width: width, height: height)
        .background(Palette.checkerB)
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.border, lineWidth: 1))
    }

    private func drawGridLines(_ ctx: GraphicsContext, _ size: CGSize, rows: Int) {
        var path = Path()
        for i in 0...spriteW {
            let x = CGFloat(i) * cell
            path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height))
        }
        for i in 0...rows {
            let y = CGFloat(i) * cell
            path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y))
        }
        ctx.stroke(path, with: .color(Palette.border.opacity(0.5)), lineWidth: 1)
    }
}
