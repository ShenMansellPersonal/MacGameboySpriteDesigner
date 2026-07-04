import SwiftUI

struct PaletteView: View {
    @EnvironmentObject var store: SpriteStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("PALETTE")
                .font(.system(.caption2, design: .monospaced)).tracking(1)
                .foregroundStyle(.secondary)

            ForEach(0..<4, id: \.self) { i in
                Button {
                    store.currentColor = UInt8(i)
                } label: {
                    swatch(i)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [])
            }
        }
        .frame(width: 170, alignment: .leading)
    }

    private func swatch(_ i: Int) -> some View {
        let selected = Int(store.currentColor) == i
        return HStack(spacing: 10) {
            chip(i)
            Text(Palette.labels[i]).font(.system(.callout, design: .monospaced))
            Spacer()
            Text("\(i + 1)").font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary)
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(selected ? Color.accentColor.opacity(0.18) : .clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(selected ? Color.accentColor : .clear, lineWidth: 2)
        )
        .contentShape(Rectangle())
    }

    private func chip(_ i: Int) -> some View {
        Group {
            if let c = Palette.color(i) {
                RoundedRectangle(cornerRadius: 5).fill(c)
            } else {
                Canvas { ctx, size in drawChecker(ctx, size, squares: 4) }
                    .clipShape(RoundedRectangle(cornerRadius: 5))
            }
        }
        .frame(width: 26, height: 26)
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Palette.border, lineWidth: 1))
    }
}
