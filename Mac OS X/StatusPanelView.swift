import SwiftUI

/// Right-side status panel matching the original Bolo layout:
/// - Player icons (4x4 grid)
/// - Pill icons (4x4 grid)
/// - Base icons (4x4 grid)
/// - Builder status + base inventory bars
/// - Tank inventory bars (4 vertical)
struct StatusPanelView: View {
    @ObservedObject var gameState: BoloGameState

    var body: some View {
        VStack(spacing: 6) {
            // Player status icons
            IconGridView(icons: gameState.playerIcons, label: "Players")

            // Pill status icons
            IconGridView(icons: gameState.pillIcons, label: "Pillboxes")

            // Base status icons
            IconGridView(icons: gameState.baseIcons, label: "Bases")

            Spacer(minLength: 4)

            // Bottom section: base bars + builder on left, tank bars on right
            HStack(alignment: .bottom, spacing: 8) {
                // Left: builder status + base inventory
                VStack(spacing: 4) {
                    BuilderStatusSwiftUIView(
                        state: gameState.builderState,
                        direction: gameState.builderDirection
                    )
                    .frame(width: 32, height: 32)

                    // Base inventory (horizontal bars)
                    InventoryBar(value: gameState.baseShells, label: "S", orientation: .horizontal)
                    InventoryBar(value: gameState.baseMines, label: "M", orientation: .horizontal)
                    InventoryBar(value: gameState.baseArmour, label: "A", orientation: .horizontal)
                }
                .frame(maxWidth: .infinity)

                // Right: tank inventory (vertical bars)
                HStack(spacing: 3) {
                    InventoryBar(value: gameState.tankShells, label: "S", orientation: .vertical)
                    InventoryBar(value: gameState.tankMines, label: "M", orientation: .vertical)
                    InventoryBar(value: gameState.tankArmour, label: "A", orientation: .vertical)
                    InventoryBar(value: gameState.tankTrees, label: "T", orientation: .vertical)
                }
                .frame(height: 100)
            }
        }
        .padding(6)
        .frame(width: 180)
        .background(Color(nsColor: NSColor(white: 0.15, alpha: 1)))
    }
}

// MARK: - Icon Grid

struct IconGridView: View {
    let icons: [String?]
    let label: String

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 4)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 2) {
            ForEach(0..<16, id: \.self) { i in
                if let name = icons[i] {
                    Image(name)
                        .resizable()
                        .interpolation(.none)
                        .frame(width: 20, height: 20)
                } else {
                    Color.clear
                        .frame(width: 20, height: 20)
                }
            }
        }
    }
}

// MARK: - Inventory Bar

enum BarOrientation {
    case horizontal, vertical
}

struct InventoryBar: View {
    let value: CGFloat
    let label: String
    let orientation: BarOrientation

    var body: some View {
        switch orientation {
        case .horizontal:
            HStack(spacing: 2) {
                Text(label)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundColor(.gray)
                    .frame(width: 10)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(Color(white: 0.08))
                        Rectangle()
                            .fill(Color.green)
                            .frame(width: geo.size.width * min(max(value, 0), 1))
                    }
                }
                .frame(height: 10)
                .clipShape(RoundedRectangle(cornerRadius: 1))
            }

        case .vertical:
            VStack(spacing: 2) {
                GeometryReader { geo in
                    ZStack(alignment: .bottom) {
                        Rectangle()
                            .fill(Color(white: 0.08))
                        Rectangle()
                            .fill(Color.green)
                            .frame(height: geo.size.height * min(max(value, 0), 1))
                    }
                }
                .frame(width: 16)
                .clipShape(RoundedRectangle(cornerRadius: 1))

                Text(label)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundColor(.gray)
            }
        }
    }
}

// MARK: - Builder Status (SwiftUI)

struct BuilderStatusSwiftUIView: View {
    let state: GSBuilderStatusViewState
    let direction: CGFloat

    var body: some View {
        Canvas { context, size in
            let cx = size.width / 2
            let cy = size.height / 2

            switch state {
            case .direction:
                // Draw arrow pointing in direction
                var path = Path()
                // Arrow line
                path.move(to: CGPoint(x: 0, y: 0))
                path.addLine(to: CGPoint(x: size.width * 0.4, y: 0))
                // Arrow head
                path.move(to: CGPoint(x: size.width * 0.25, y: size.height * 0.1))
                path.addLine(to: CGPoint(x: size.width * 0.4, y: 0))
                path.addLine(to: CGPoint(x: size.width * 0.25, y: -size.height * 0.1))
                // Center dot
                path.addEllipse(in: CGRect(x: -2, y: -2, width: 4, height: 4))

                let transform = CGAffineTransform(translationX: cx, y: cy)
                    .rotated(by: -direction) // Negate for screen coordinates
                let transformed = path.applying(transform)

                context.stroke(transformed, with: .color(.white), lineWidth: 1.5)
                context.fill(transformed, with: .color(.white))

            case .dead:
                // Stipple circle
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
