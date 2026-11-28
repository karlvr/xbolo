import SwiftUI

/// The status instruments of the original Bolo, drawn as separate black cards:
/// tanks, pillboxes, bases and the stock of the nearest base on the left, and
/// kills, deaths, the builder and the tank stock on the right.
///
/// The art is pixel art at 1×. Use a `scale` of 2 next to a map at 2× zoom, so
/// that one pixel of the art is as large as one pixel of the map.
struct StatusSectionsView: View {
    @ObservedObject var gameState: BoloGameState
    let scale: CGFloat

    /// Returns the size of the instruments at the scale.
    static func size(scale: CGFloat) -> CGSize {
        CGSize(
            width: (StatusArt.leftColumnWidth + StatusArt.columnGap + StatusArt.rightColumnWidth) * scale,
            height: StatusArt.height * scale
        )
    }

    var body: some View {
        HStack(alignment: .top, spacing: StatusArt.columnGap * scale) {
            VStack(spacing: 0) {
                IconGridSection(imageName: "StatusTanks", icons: gameState.playerIcons, scale: scale)
                    .padding(.bottom, 4 * scale)
                IconGridSection(imageName: "StatusPills", icons: gameState.pillIcons, scale: scale)
                    .padding(.bottom, 4 * scale)
                IconGridSection(imageName: "StatusBases", icons: gameState.baseIcons, scale: scale)
                    .padding(.bottom, 2 * scale)
                BaseStocksSection(gameState: gameState, scale: scale)
            }
            TankStocksSection(gameState: gameState, scale: scale)
        }
    }
}

/// Sizes of the status art at 1×, in points. The section images come from the
/// original status panel, so the overlay positions below match that art.
private enum StatusArt {
    static let leftColumnWidth: CGFloat = 90
    static let rightColumnWidth: CGFloat = 55
    static let columnGap: CGFloat = 4
    static let height: CGFloat = 242
    static let iconGridSectionHeight: CGFloat = 66
    static let baseStocksHeight: CGFloat = 34
    static let iconSize: CGFloat = 12
}

// MARK: - Section card

/// A black card that shows one section image of the status art, with content on
/// top of it in the coordinates of the art at 1×.
private struct SectionCard<Content: View>: View {
    let imageName: String
    let size: CGSize
    let scale: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack(alignment: .topLeading) {
            Image(imageName)
                .resizable()
                .interpolation(.none)
                .frame(width: size.width * scale, height: size.height * scale)
            content()
        }
        .frame(width: size.width * scale, height: size.height * scale, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 4 * scale))
        .overlay(RoundedRectangle(cornerRadius: 4 * scale).strokeBorder(GraphiteTheme.ring, lineWidth: 1))
    }
}

// MARK: - Tanks, pillboxes and bases

/// A section that shows up to 16 status icons in rows of 6, 4 and 6 around the
/// large icon in the art.
private struct IconGridSection: View {
    let imageName: String
    let icons: [String?]
    let scale: CGFloat

    private static let columnX: [CGFloat] = [4, 18, 32, 46, 60, 74]
    private static let rowY: [CGFloat] = [4, 27, 50]
    /// The columns of the middle row, which leaves space for the large icon.
    private static let middleRowColumns = [0, 1, 4, 5]

    var body: some View {
        SectionCard(
            imageName: imageName,
            size: CGSize(width: StatusArt.leftColumnWidth, height: StatusArt.iconGridSectionHeight),
            scale: scale
        ) {
            ForEach(0..<min(icons.count, 16), id: \.self) { index in
                if let name = icons[index] {
                    let origin = Self.origin(of: index)
                    Image(name)
                        .resizable()
                        .interpolation(.none)
                        .frame(width: StatusArt.iconSize * scale, height: StatusArt.iconSize * scale)
                        .offset(x: origin.x * scale, y: origin.y * scale)
                }
            }
        }
    }

    /// Returns the top-left corner of the icon at the index, in points at 1×.
    private static func origin(of index: Int) -> CGPoint {
        switch index {
        case 0..<6:
            return CGPoint(x: columnX[index], y: rowY[0])
        case 6..<10:
            return CGPoint(x: columnX[middleRowColumns[index - 6]], y: rowY[1])
        default:
            return CGPoint(x: columnX[index - 10], y: rowY[2])
        }
    }
}

// MARK: - Nearest base stock

/// The shells, mines and armour of the nearest friendly base.
private struct BaseStocksSection: View {
    @ObservedObject var gameState: BoloGameState
    let scale: CGFloat

    var body: some View {
        SectionCard(
            imageName: "StatusBaseStocks",
            size: CGSize(width: StatusArt.leftColumnWidth, height: StatusArt.baseStocksHeight),
            scale: scale
        ) {
            bar(gameState.baseShells, y: 5)
            bar(gameState.baseMines, y: 15)
            bar(gameState.baseArmour, y: 25)
        }
    }

    private func bar(_ value: CGFloat, y: CGFloat) -> some View {
        PixelBar(value: value, orientation: .horizontal)
            .frame(width: 70 * scale, height: 3 * scale)
            .offset(x: 16 * scale, y: y * scale)
    }
}

// MARK: - Kills, deaths, builder and tank stock

/// Kills, deaths, the builder status, and the shells, mines, armour and trees of
/// the tank.
private struct TankStocksSection: View {
    @ObservedObject var gameState: BoloGameState
    let scale: CGFloat

    var body: some View {
        SectionCard(
            imageName: "StatusTankStocks",
            size: CGSize(width: StatusArt.rightColumnWidth, height: StatusArt.height),
            scale: scale
        ) {
            BuilderStatusSwiftUIView(state: gameState.builderState, direction: gameState.builderDirection)
                .frame(width: 33 * scale, height: 33 * scale)
                .offset(x: 11 * scale, y: 11 * scale)

            count(gameState.tankKills, centreY: 75)
            count(gameState.tankDeaths, centreY: 90)

            bar(gameState.tankShells, x: 8)
            bar(gameState.tankMines, x: 20)
            bar(gameState.tankArmour, x: 32)
            bar(gameState.tankTrees, x: 44)
        }
    }

    private func count(_ value: Int, centreY: CGFloat) -> some View {
        Text("\(value)")
            .font(.system(size: 11 * scale).monospacedDigit())
            .foregroundColor(.white)
            .frame(width: 30 * scale, height: 14 * scale)
            .offset(x: 22 * scale, y: (centreY - 7) * scale)
    }

    private func bar(_ value: CGFloat, x: CGFloat) -> some View {
        PixelBar(value: value, orientation: .vertical)
            .frame(width: 3 * scale, height: 80 * scale)
            .offset(x: x * scale, y: 144 * scale)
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
                Color.clear // the section art draws the track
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
    @Environment(\.displayScale) private var displayScale

    /// The side of the builder art, in Mac Bolo pixels.
    private static let artSide = 33
    /// The side of the disc of a dead builder, in Mac Bolo pixels.
    private static let deadDiscSide = 31
    /// The square of the radius of that disc, in Mac Bolo pixels from the
    /// middle pixel. With it, the disc has the same pixels as in Mac Bolo.
    private static let deadDiscRadiusSquared = 234

    var body: some View {
        Canvas { context, size in
            let cx = size.width / 2
            let cy = size.height / 2
            // The art was drawn for a 33-point view.
            let lineWidth = 1.5 * size.width / 33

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
                context.stroke(transformed, with: .color(.white), lineWidth: lineWidth)
                context.fill(transformed, with: .color(.white))

            case .dead:
                context.fill(Self.deadBuilderPath(in: size, displayScale: displayScale),
                             with: .color(.white), style: FillStyle(antialiased: false))

            case .ready:
                break

            @unknown default:
                break
            }
        }
    }

    /// Returns the white pixels of a dead builder, at the size of the view:
    /// a disc with a checkerboard of single pixels, as Mac Bolo draws it. The
    /// black pixels of the checkerboard are the black of the panel.
    private static func deadBuilderPath(in size: CGSize, displayScale: CGFloat) -> Path {
        // One Mac Bolo pixel, in whole screen pixels, so that the
        // checkerboard stays sharp.
        let scale = max(displayScale, 1)
        let pixel = max(1, (size.width / CGFloat(artSide) * scale).rounded(.down)) / scale
        let discSide = CGFloat(deadDiscSide) * pixel
        let origin = CGPoint(x: ((size.width - discSide) / 2 * scale).rounded() / scale,
                             y: ((size.height - discSide) / 2 * scale).rounded() / scale)
        let middle = deadDiscSide / 2

        var path = Path()
        for y in 0..<deadDiscSide {
            for x in 0..<deadDiscSide where (x + y) % 2 == 0 {
                let dx = x - middle, dy = y - middle
                if dx * dx + dy * dy <= deadDiscRadiusSquared {
                    path.addRect(CGRect(x: origin.x + CGFloat(x) * pixel, y: origin.y + CGFloat(y) * pixel,
                                        width: pixel, height: pixel))
                }
            }
        }
        return path
    }
}
