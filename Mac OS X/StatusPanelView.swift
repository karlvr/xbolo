import SwiftUI

/// Right-side status panel reproducing the exact original Bolo layout.
/// Uses the StatusBackground image as the panel chrome (with decorative icons
/// for tank/pillbox/base baked in), then overlays dynamic status icons and
/// bars at their exact XIB pixel positions.
///
/// Original panel: 198x274 points (NSView coords, origin bottom-left).
/// SwiftUI uses top-left origin, so Y is flipped: swiftY = 274 - nsY - height.
struct StatusPanelView: View {
    /// The grey of the panel background image. Use this colour to fill space
    /// next to the panel, so that the space joins the panel without an edge.
    static let chromeColor = Color(.sRGB, red: 128 / 255, green: 128 / 255, blue: 128 / 255)

    @ObservedObject var gameState: BoloGameState

    private let panelWidth: CGFloat = 198
    private let panelHeight: CGFloat = 274

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Background image (contains the gray chrome, section dividers,
            // and decorative tank/pillbox/base icons)
            Image("StatusBackground")
                .resizable()
                .interpolation(.none)
                .frame(width: panelWidth, height: panelHeight)

            // Dynamic status icons overlaid at exact positions

            // Player icons (6-4-6 grid)
            iconGrid646(icons: gameState.playerIcons, nsBaseY: 242)

            // Pill icons (6-4-6 grid)
            iconGrid646(icons: gameState.pillIcons, nsBaseY: 172)

            // Base icons (6-4-6 grid)
            iconGrid646(icons: gameState.baseIcons, nsBaseY: 102)

            // Kills/Deaths text
            Text("\(gameState.tankKills)")
                .font(.system(size: 11))
                .foregroundColor(.white)
                .position(x: 144 + 16, y: flipY(176, h: 14) + 7)
            Text("\(gameState.tankDeaths)")
                .font(.system(size: 11))
                .foregroundColor(.white)
                .position(x: 144 + 16, y: flipY(161, h: 14) + 7)

            // Builder status
            BuilderStatusSwiftUIView(
                state: gameState.builderState,
                direction: gameState.builderDirection
            )
            .frame(width: 33, height: 33)
            .position(x: 134 + 16.5, y: flipY(214, h: 33) + 16.5)

            // Tank inventory bars (vertical, 3px wide, 80px tall)
            PixelBar(value: gameState.tankShells, orientation: .vertical)
                .frame(width: 3, height: 80)
                .position(x: 131 + 1.5, y: flipY(34, h: 80) + 40)
            PixelBar(value: gameState.tankMines, orientation: .vertical)
                .frame(width: 3, height: 80)
                .position(x: 143 + 1.5, y: flipY(34, h: 80) + 40)
            PixelBar(value: gameState.tankArmour, orientation: .vertical)
                .frame(width: 3, height: 80)
                .position(x: 155 + 1.5, y: flipY(34, h: 80) + 40)
            PixelBar(value: gameState.tankTrees, orientation: .vertical)
                .frame(width: 3, height: 80)
                .position(x: 167 + 1.5, y: flipY(34, h: 80) + 40)

            // Base inventory bars (horizontal, 70px wide, 3px tall)
            PixelBar(value: gameState.baseShells, orientation: .horizontal)
                .frame(width: 70, height: 3)
                .position(x: 36 + 35, y: flipY(42, h: 3) + 1.5)
            PixelBar(value: gameState.baseMines, orientation: .horizontal)
                .frame(width: 70, height: 3)
                .position(x: 36 + 35, y: flipY(32, h: 3) + 1.5)
            PixelBar(value: gameState.baseArmour, orientation: .horizontal)
                .frame(width: 70, height: 3)
                .position(x: 36 + 35, y: flipY(22, h: 3) + 1.5)
        }
        .frame(width: panelWidth, height: panelHeight)
        .clipped()
    }

    /// Convert NSView Y coordinate (origin bottom-left) to SwiftUI Y (origin top-left).
    private func flipY(_ nsY: CGFloat, h: CGFloat) -> CGFloat {
        panelHeight - nsY - h
    }

    /// Renders 16 icons in the 6-4-6 grid pattern at exact XIB positions.
    @ViewBuilder
    private func iconGrid646(icons: [String?], nsBaseY: CGFloat) -> some View {
        let xPositions: [CGFloat] = [24, 38, 52, 66, 80, 94]
        let iconSize: CGFloat = 12

        // Row 0: indices 0-5 at nsBaseY
        ForEach(0..<6, id: \.self) { col in
            iconView(icons[col])
                .position(
                    x: xPositions[col] + iconSize / 2,
                    y: flipY(nsBaseY, h: iconSize) + iconSize / 2
                )
        }

        // Row 1: indices 6-9 at nsBaseY - 23 (cols 0,1,4,5)
        let row1Cols = [0, 1, 4, 5]
        ForEach(0..<4, id: \.self) { i in
            iconView(icons[6 + i])
                .position(
                    x: xPositions[row1Cols[i]] + iconSize / 2,
                    y: flipY(nsBaseY - 23, h: iconSize) + iconSize / 2
                )
        }

        // Row 2: indices 10-15 at nsBaseY - 46
        ForEach(0..<6, id: \.self) { col in
            iconView(icons[10 + col])
                .position(
                    x: xPositions[col] + iconSize / 2,
                    y: flipY(nsBaseY - 46, h: iconSize) + iconSize / 2
                )
        }
    }

    @ViewBuilder
    private func iconView(_ name: String?) -> some View {
        if let name = name {
            Image(name)
                .resizable()
                .interpolation(.none)
                .frame(width: 12, height: 12)
        } else {
            Color.clear.frame(width: 12, height: 12)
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
                Color.clear // transparent background — the StatusBackground image provides the chrome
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
