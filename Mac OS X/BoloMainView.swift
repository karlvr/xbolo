import SwiftUI

/// The colours of the game window: dark graphite around the pixel-art map and
/// instruments, with a slight cool tint.
enum GraphiteTheme {
    /// The ground of the window, behind the panels.
    static let ground = Color(rgb: 0x15181B)
    /// The title bar and the message bar.
    static let bar = Color(rgb: 0x1B1F23)
    /// The edge between a bar and the ground.
    static let barEdge = Color(rgb: 0x0A0C0E)
    /// Cards such as the tool rail and the Players list.
    static let panel = Color(rgb: 0x1E2327)
    /// The outline of cards and fields.
    static let ring = Color(rgb: 0x2C3238)
    /// The inside of a text field.
    static let field = Color(rgb: 0x111417)
    static let primaryText = Color(rgb: 0xE6EAED)
    static let secondaryText = Color(rgb: 0x9BA5AC)
    /// The selected builder tool.
    static let accent = Color(rgb: 0x4CD27B)

    /// The colour of the title bar, for the window.
    static let barNSColor = NSColor(srgbRed: 0x1B / 255, green: 0x1F / 255, blue: 0x23 / 255, alpha: 1)
}

private extension Color {
    init(rgb: UInt32) {
        self.init(
            .sRGB,
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255
        )
    }
}

/// The players who get a message. The raw value is the message type of the
/// game engine: MSGEVERYONE, MSGALLIES or MSGNEARBY.
enum MessageTarget: Int32, CaseIterable, Identifiable {
    case all = 0
    case allies = 1
    case nearby = 2

    var id: Self { self }

    var title: String {
        switch self {
        case .all: return "All"
        case .allies: return "Allies"
        case .nearby: return "Nearby"
        }
    }

    /// The placeholder text of the message field.
    var placeholder: String {
        switch self {
        case .all: return "Message all players"
        case .allies: return "Message your allies"
        case .nearby: return "Message nearby players"
        }
    }
}

/// The state of the game window that the player controls: the panels it shows,
/// the builder tool, and the message that the player writes.
final class BoloMainViewModel: ObservableObject {
    /// True when the window shows the status column.
    @Published var showsStatus = true
    /// True when the status column shows the instruments at 1× instead of 2×.
    @Published var compactStatus = false
    /// True when the window shows the builder tool rail.
    @Published var showsToolRail = true
    /// True when the message bar shows one line until the player starts a message.
    @Published var compactMessageBar = false
    @Published var builderTool: BuilderTool = .tree
    /// The players who get the next message.
    @Published var messageTarget: MessageTarget = .all
    /// True while the message field is open for the player to write a message.
    @Published var isComposingMessage = false
}

/// The content of the game window: builder tools on the left, the map in the
/// middle, the status instruments and the players on the right, and the
/// message bar at the bottom.
///
/// The panels keep their size. A larger window gives the map more space, so the
/// player sees more of the map at the same zoom.
struct BoloMainView: View {
    let controller: GSXBoloController
    @ObservedObject var model: BoloMainViewModel
    // The subviews observe the game state. This view does not, so that game
    // updates do not update the map and the tool rail.
    let gameState = BoloGameState.shared
    @State private var sideColumnShowsPlayers = false

    /// The space between the panels and around them.
    static let gap: CGFloat = 12

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: Self.gap) {
                if model.showsToolRail {
                    ToolRail(controller: controller, model: model)
                }

                MapFrame(controller: controller)

                if model.showsStatus {
                    SideColumn(
                        gameState: gameState,
                        controller: controller,
                        scale: model.compactStatus ? 1 : 2,
                        showsPlayers: $sideColumnShowsPlayers
                    )
                }
            }
            .padding(Self.gap)

            MessageBar(
                controller: controller,
                model: model,
                gameState: gameState,
                showsPlayersButton: !(model.showsStatus && sideColumnShowsPlayers)
            )
        }
        .background(GraphiteTheme.ground)
    }

    /// Returns a hosting view for the game window content. The hosting view
    /// sets only a minimum size, so that the player can make the window larger.
    static func makeHostingView(controller: GSXBoloController, model: BoloMainViewModel) -> NSView {
        let hostingView = NSHostingView(rootView: BoloMainView(controller: controller, model: model))
        hostingView.sizingOptions = [.minSize]
        return hostingView
    }
}

// MARK: - Map

/// The map in a black frame with rounded corners.
private struct MapFrame: View {
    let controller: GSXBoloController

    /// The smallest map side: 10 tiles at 2× zoom.
    static let minimumSide: CGFloat = 320

    var body: some View {
        BoloMapViewRepresentable(controller: controller)
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.black))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(GraphiteTheme.ring, lineWidth: 1))
            .frame(minWidth: Self.minimumSide, maxWidth: .infinity, minHeight: Self.minimumSide, maxHeight: .infinity)
    }
}

// MARK: - Status column

/// The status instruments, with the Players list below them when the column
/// has room for it.
private struct SideColumn: View {
    let gameState: BoloGameState
    let controller: GSXBoloController
    let scale: CGFloat
    /// Set to true when the column shows the Players list.
    @Binding var showsPlayers: Bool

    var body: some View {
        let statusSize = StatusSectionsView.size(scale: scale)
        GeometryReader { geometry in
            let fits = geometry.size.height >= statusSize.height + BoloMainView.gap + PlayersCard.minimumHeight
            VStack(spacing: BoloMainView.gap) {
                StatusSectionsView(gameState: gameState, scale: scale)
                if fits {
                    PlayersCard(gameState: gameState, controller: controller)
                        .frame(maxHeight: .infinity)
                }
            }
            .preference(key: PlayersFitKey.self, value: fits)
        }
        .frame(width: statusSize.width)
        .frame(minHeight: statusSize.height, maxHeight: .infinity, alignment: .top)
        .onPreferenceChange(PlayersFitKey.self) { showsPlayers = $0 }
    }
}

/// True when the status column has room for the Players list.
private struct PlayersFitKey: PreferenceKey {
    static var defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

// MARK: - Tool rail

/// The builder tools, then the view controls at the bottom of the rail.
private struct ToolRail: View {
    let controller: GSXBoloController
    @ObservedObject var model: BoloMainViewModel

    var body: some View {
        VStack(spacing: 6) {
            ForEach(BuilderTool.allCases, id: \.self) { tool in
                ToolButton(tool: tool, isSelected: model.builderTool == tool) {
                    controller.builderTool = Int32(tool.rawValue)
                }
            }

            Spacer(minLength: 6)

            Rectangle()
                .fill(GraphiteTheme.ring)
                .frame(height: 1)
                .padding(.horizontal, 4)

            RailButton(title: "Zoom In", systemImage: "plus.magnifyingglass") { controller.zoomIn(nil) }
            RailButton(title: "Zoom Out", systemImage: "minus.magnifyingglass") { controller.zoomOut(nil) }
            RailButton(title: "Tank Center", systemImage: "scope") { controller.tankCenter(nil) }
            RailButton(title: "Pill Center", systemImage: "eye") { controller.pillCenter(nil) }
        }
        .padding(6)
        .frame(width: 56)
        .frame(maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(GraphiteTheme.panel))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(GraphiteTheme.ring, lineWidth: 1))
    }
}

/// A builder tool with its pixel-art icon. The selected tool has an accent ring.
private struct ToolButton: View {
    let tool: BuilderTool
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(tool.imageName)
                .resizable()
                .interpolation(.none)
                .frame(width: 32, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .frame(width: 44, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .fill(isSelected ? GraphiteTheme.accent.opacity(0.16) : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(isSelected ? GraphiteTheme.accent : Color.clear, lineWidth: 2)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tool.title)
        .accessibilityLabel(tool.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A view control in the tool rail, with an SF Symbol.
private struct RailButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .regular))
                .foregroundColor(Color(white: 0.72))
                .frame(width: 44, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}
