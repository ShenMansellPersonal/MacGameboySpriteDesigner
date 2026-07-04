import SwiftUI

struct ControlsView: View {
    @EnvironmentObject var store: SpriteStore

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            previewSection
            Divider()
            editSection
            shiftSection
        }
        .frame(width: 250, alignment: .leading)
    }

    // MARK: Preview

    private var previewSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("PREVIEW")
            HStack(alignment: .top, spacing: 16) {
                previewBox(48)
                previewBox(144)
            }
        }
    }

    private func previewBox(_ size: CGFloat) -> some View {
        SpriteCanvas(pixels: store.active.pixels)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.border, lineWidth: 1))
    }

    // MARK: Edit

    private var editSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("EDIT")
            HStack(spacing: 8) {
                Button("Clear") { store.clear() }
                Button("Fill") { store.fill() }
            }
            HStack(spacing: 8) {
                Button("Flip H") { store.flipHorizontal() }
                Button("Flip V") { store.flipVertical() }
            }
        }
        .font(.system(.callout, design: .monospaced))
    }

    // MARK: Shift

    private var shiftSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("SHIFT PIXELS")
            VStack(spacing: 6) {
                arrow("arrow.up", dx: 0, dy: -1)
                HStack(spacing: 6) {
                    arrow("arrow.left", dx: -1, dy: 0)
                    arrow("arrow.down", dx: 0, dy: 1)
                    arrow("arrow.right", dx: 1, dy: 0)
                }
            }
        }
    }

    private func arrow(_ symbol: String, dx: Int, dy: Int) -> some View {
        Button { store.shift(dx: dx, dy: dy) } label: {
            Image(systemName: symbol).frame(width: 30, height: 24)
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(.caption2, design: .monospaced)).tracking(1)
            .foregroundStyle(.secondary)
    }
}
