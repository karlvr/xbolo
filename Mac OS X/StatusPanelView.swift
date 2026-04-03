import SwiftUI

/// Right-side status panel reproducing the exact original Bolo layout.
/// Original panel: 198x274 points.
/// Icons are 12x12 in a 6-4-6 grid pattern (6 columns, with middle rows
/// having only 4 icons — skipping columns 2 and 3).
/// Column x-positions: 24, 38, 52, 66, 80, 94 (14px spacing, 12px icons).
struct StatusPanelView: View {
    @ObservedObject var gameState: BoloGameState

    var body: some View {
        VStack(spacing: 0) {
            // Player icons (y=242,219,196 in original — top of panel)
            IconGrid646(icons: gameState.playerIcons)
                .padding(.top, 20)

            Spacer().frame(height: 2)

            // Pill icons (y=172,149,126)
            IconGrid646(icons: gameState.pillIcons)

            Spacer().frame(height: 2)

            // Base icons (y=102,79,56)
            IconGrid646(icons: gameState.baseIcons)

            Spacer()

            // Bottom section: builder + kills/deaths on right, base bars on left, tank bars on far right
            HStack(alignment: .top, spacing: 0) {
                // Left: base inventory bars (horizontal)
                VStack(alignment: .leading, spacing: 7) {
                    PixelBar(value: gameState.baseShells, orientation: .horizontal)
                        .frame(width: 70, height: 3)
                    PixelBar(value: gameState.baseMines, orientation: .horizontal)
                        .frame(width: 70, height: 3)
                    PixelBar(value: gameState.baseArmour, orientation: .horizontal)
                        .frame(width: 70, height: 3)
                }
                .padding(.leading, 36)
                .padding(.top, 38)

                Spacer()

                // Right side: builder, kills/deaths, and tank bars
                VStack(alignment: .trailing, spacing: 0) {
                    // Builder status + kills/deaths row
                    HStack(alignment: .top, spacing: 4) {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(gameState.tankKills)")
                                .font(.system(size: 11))
                                .foregroundColor(.white)
                                .frame(width: 32, alignment: .leading)
                            Text("\(gameState.tankDeaths)")
                                .font(.system(size: 11))
                                .foregroundColor(.white)
                                .frame(width: 32, alignment: .leading)
                        }
                        BuilderStatusSwiftUIView(
                            state: gameState.builderState,
                            direction: gameState.builderDirection
                        )
                        .frame(width: 33, height: 33)
                    }

                    Spacer().frame(height: 4)

                    // Tank inventory bars (4 vertical, 3px wide, 80px tall)
                    HStack(spacing: 9) {
                        PixelBar(value: gameState.tankShells, orientation: .vertical)
                            .frame(width: 3, height: 80)
                        PixelBar(value: gameState.tankMines, orientation: .vertical)
                            .frame(width: 3, height: 80)
                        PixelBar(value: gameState.tankArmour, orientation: .vertical)
                            .frame(width: 3, height: 80)
                        PixelBar(value: gameState.tankTrees, orientation: .vertical)
                            .frame(width: 3, height: 80)
                    }
                }
                .padding(.trailing, 8)
            }
            .padding(.bottom, 8)
        }
        .frame(width: 198)
        .background(Color(nsColor: NSColor(white: 0.15, alpha: 1)))
    }
}

// MARK: - 6-4-6 Icon Grid

/// Displays 16 icons in the original Bolo 6-4-6 arrangement:
/// - Row 0: 6 icons (indices 0–5)
/// - Row 1: 4 icons (indices 6–9, centered with gaps at columns 2–3)
/// - Row 2: 6 icons (indices 10–15)
private struct IconGrid646: View {
    let icons: [String?]

    private let iconSize: CGFloat = 12
    private let colSpacing: CGFloat = 2  // 14px centers - 12px icon = 2px gap
    private let rowSpacing: CGFloat = 11 // 23px row pitch - 12px icon = 11px gap

    var body: some View {
        VStack(spacing: rowSpacing) {
            // Row 0: 6 icons
            HStack(spacing: colSpacing) {
                ForEach(0..<6, id: \.self) { i in
                    iconView(index: i)
                }
            }

            // Row 1: 4 icons with gap in middle
            HStack(spacing: colSpacing) {
                iconView(index: 6)
                iconView(index: 7)
                Color.clear.frame(width: iconSize, height: iconSize)
                Color.clear.frame(width: iconSize, height: iconSize)
                iconView(index: 8)
                iconView(index: 9)
            }

            // Row 2: 6 icons
            HStack(spacing: colSpacing) {
                ForEach(0..<6, id: \.self) { i in
                    iconView(index: 10 + i)
                }
            }
        }
    }

    @ViewBuilder
    private func iconView(index: Int) -> some View {
        if let name = icons[index] {
            Image(name)
                .resizable()
                .interpolation(.none)
                .frame(width: iconSize, height: iconSize)
        } else {
            Color.clear
                .frame(width: iconSize, height: iconSize)
        }
    }
}

// MARK: - Pixel-accurate status bar

private struct PixelBar: View {
    let value: CGFloat
    let orientation: Orientation

    enum Orientation {
        case horizontal, vertical
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: orientation == .horizontal ? .leading : .bottom) {
                Rectangle().fill(Color(white: 0.08))
                switch orientation {
                case .horizontal:
                    Rectangle()
                        .fill(Color.green)
                        .frame(width: geo.size.width * clamped)
                case .vertical:
                    Rectangle()
                        .fill(Color.green)
                        .frame(height: geo.size.height * clamped)
                }
            }
        }
    }

    private var clamped: CGFloat { min(max(value, 0), 1) }
}

// MARK: - Builder Status

struct BuilderStatusSwiftUIView: View {
    let state: GSBuilderStatusViewState
    let direction: CGFloat

    var body: some View {
        Canvas { context, size in
            let cx = size.width / 2
            let cy = size.height / 2

            switch state {
            case .direction:
                var path = Path()
                path.addEllipse(in: CGRect(x: -2, y: -2, width: 4, height: 4))
                path.move(to: CGPoint(x: size.width * 0.25, y: size.height * 0.125))
                path.addLine(to: CGPoint(x: size.width * 0.5, y: 0))
                path.addLine(to: CGPoint(x: size.width * 0.25, y: -size.height * 0.125))
                path.move(to: .zero)
                path.addLine(to: CGPoint(x: size.width * 0.5, y: 0))

                let transform = CGAffineTransform(translationX: cx, y: cy).rotated(by: -direction)
                let transformed = path.applying(transform)
                context.stroke(transformed, with: .color(.white), lineWidth: 1.5)
                context.fill(transformed, with: .color(.white))

            case .dead:
                let oval = Path(ellipseIn: CGRect(x: 2, y: 2, width: size.width - 4, height: size.height - 4))
                context.fill(oval, with: .color(.gray.opacity(0.5)))
                context.stroke(oval, with: .color(.gray), lineWidth: 1)

            case .ready:
                break

            @unknown default:
                break
            }
        }
    }
}
