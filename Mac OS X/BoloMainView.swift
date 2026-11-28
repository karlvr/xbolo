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

/// The state of the game window that the player controls: the builder tool,
/// and the message that the player writes.
final class BoloMainViewModel: ObservableObject {
    @Published var builderTool: BuilderTool = .tree
    /// The players who get the next message.
    @Published var messageTarget: MessageTarget = .all
    /// True while the message field is open for the player to write a message.
    @Published var isComposingMessage = false
    /// The zoom that the toast over the map shows. It is not published here,
    /// so that a zoom does not update the whole window.
    let zoomToast = ZoomToastModel()
}

/// The map zoom that the zoom toast shows for a moment after the player
/// zooms in or out.
final class ZoomToastModel: ObservableObject {
    /// One showing of the toast.
    struct Notice: Equatable {
        /// The map zoom, where 1 is one game pixel for each point.
        let zoom: CGFloat
        /// A number that is new for each showing, so that the toast shows
        /// again for the same zoom.
        let serial: Int
    }

    /// The last zoom to show, or nil before the first.
    @Published private(set) var notice: Notice?

    /// Shows `zoom` in the toast for a moment. Call it on the main thread.
    func show(zoom: CGFloat) {
        notice = Notice(zoom: zoom, serial: (notice?.serial ?? 0) + 1)
    }
}

/// The layout of the game window for one content size, and the size rules of
/// the window.
///
/// The map has a scale of 2 when the map area has room for 15 tiles at 2×, and
/// a scale of 1 otherwise. The status instruments have a scale of 2 only when
/// the Players list also fits under the 2× instruments. The Players list shows
/// under the instruments when it fits. The map is never taller than it is
/// wide, so the window must use `limitedFrameSize(_:of:)` when it resizes.
struct GameWindowLayout {
    /// The space between the panels and around them.
    static let gap: CGFloat = 12

    /// The size of the window content.
    let contentSize: CGSize

    /// The height of the row that holds the tool rail, the map and the status
    /// column.
    var mapAreaHeight: CGFloat {
        Self.mapAreaHeight(contentHeight: contentSize.height)
    }

    /// The scale of the map at the default zoom: 2 or 1.
    var mapScale: CGFloat {
        mapAreaHeight >= Self.largeMapSide ? 2 : 1
    }

    /// The scale of the status instruments: 2 or 1.
    var statusScale: CGFloat {
        mapAreaHeight >= Self.largeStatusColumnHeight ? 2 : 1
    }

    /// True when the status column has room for the Players list under the
    /// instruments.
    var showsPlayersInSideColumn: Bool {
        mapAreaHeight >= Self.statusColumnHeight(statusScale: statusScale)
    }

    /// The content size that shows 15 × 15 map tiles at 2× zoom, with the
    /// status instruments at 1× and the Players list.
    static var defaultContentSize: CGSize {
        CGSize(
            width: fixedWidth(statusScale: 1) + largeMapSide,
            height: largeMapSide + fixedHeight
        )
    }

    /// The smallest content size: the smallest map, with the status
    /// instruments at 1×.
    static var minimumContentSize: CGSize {
        let statusSize = StatusSectionsView.size(scale: 1)
        let mapAreaHeight = max(MapFrame.minimumSide, statusSize.height)
        return CGSize(
            width: fixedWidth(statusScale: 1) + MapFrame.minimumSide,
            height: mapAreaHeight + fixedHeight
        )
    }

    /// Returns the window frame size nearest to `frameSize` that keeps the
    /// minimum size and a map that is not taller than it is wide. The width
    /// does not change, except to keep the minimum width.
    static func limitedFrameSize(_ frameSize: NSSize, of window: NSWindow) -> NSSize {
        let proposed = window.contentRect(forFrameRect: NSRect(origin: .zero, size: frameSize)).size
        let minimum = minimumContentSize
        let width = max(proposed.width, minimum.width)
        let maximumHeight = maximumMapAreaHeight(contentWidth: width) + fixedHeight
        let height = min(max(proposed.height, minimum.height), maximumHeight)
        let content = NSRect(origin: .zero, size: NSSize(width: width, height: height))
        return window.frameRect(forContentRect: content).size
    }

    /// The side of a map frame that shows 15 tiles at 2× zoom.
    private static var largeMapSide: CGFloat {
        15 * 32 + 2 * MapFrame.inset
    }

    /// The height of the status column with the instruments at 2× and the
    /// smallest Players list.
    private static var largeStatusColumnHeight: CGFloat {
        statusColumnHeight(statusScale: 2)
    }

    /// Returns the height of the status column with the instruments at the
    /// scale and the smallest Players list.
    private static func statusColumnHeight(statusScale: CGFloat) -> CGFloat {
        StatusSectionsView.size(scale: statusScale).height + gap + PlayersCard.minimumHeight
    }

    /// The content height outside the map area: the margins and the message
    /// bar.
    private static var fixedHeight: CGFloat {
        2 * gap + MessageBar.height
    }

    /// The content width outside the map frame: the margins, the tool rail and
    /// the status column.
    private static func fixedWidth(statusScale: CGFloat) -> CGFloat {
        4 * gap + ToolRail.width + StatusSectionsView.size(scale: statusScale).width
    }

    private static func mapAreaHeight(contentHeight: CGFloat) -> CGFloat {
        contentHeight - fixedHeight
    }

    /// Returns the tallest map area for which the map frame is at least as wide
    /// as it is tall.
    private static func maximumMapAreaHeight(contentWidth: CGFloat) -> CGFloat {
        let widthWithLargeStatus = contentWidth - fixedWidth(statusScale: 2)
        if widthWithLargeStatus >= largeStatusColumnHeight {
            return widthWithLargeStatus
        }
        // The map area must stay shorter than the 2× status column, so that the
        // instruments stay at 1×.
        return min(largeStatusColumnHeight - 1, contentWidth - fixedWidth(statusScale: 1))
    }
}

/// The content of the game window: builder tools on the left, the map in the
/// middle, the status instruments and the players on the right, and the
/// message bar at the bottom.
///
/// The size of the window selects the layout. A larger window gives the map
/// more space, so the player sees more of the map at the same zoom.
struct BoloMainView: View {
    let controller: GSXBoloController
    @ObservedObject var model: BoloMainViewModel
    // The subviews observe the game state. This view does not, so that game
    // updates do not update the map and the tool rail.
    let gameState = BoloGameState.shared

    var body: some View {
        GeometryReader { geometry in
            let layout = GameWindowLayout(contentSize: geometry.size)
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: GameWindowLayout.gap) {
                    ToolRail(controller: controller, model: model)

                    MapFrame(controller: controller, zoomToast: model.zoomToast)

                    SideColumn(
                        gameState: gameState,
                        controller: controller,
                        scale: layout.statusScale,
                        showsPlayers: layout.showsPlayersInSideColumn
                    )
                }
                .padding(GameWindowLayout.gap)

                MessageBar(
                    controller: controller,
                    model: model,
                    gameState: gameState,
                    showsPlayersButton: !layout.showsPlayersInSideColumn
                )
            }
        }
        .background(GraphiteTheme.ground)
    }

    /// Returns a hosting view for the game window content. The hosting view
    /// does not set a size, so the window must set its minimum size from
    /// `GameWindowLayout`.
    static func makeHostingView(controller: GSXBoloController, model: BoloMainViewModel) -> NSView {
        let hostingView = NSHostingView(rootView: BoloMainView(controller: controller, model: model))
        hostingView.sizingOptions = []
        return hostingView
    }
}

// MARK: - Map

/// The map in a black frame with rounded corners.
private struct MapFrame: View {
    let controller: GSXBoloController
    let zoomToast: ZoomToastModel

    /// The space between the frame and the map.
    static let inset: CGFloat = 2
    /// The smallest frame side: a map of 320 points, which shows 20 tiles at
    /// the default zoom of a small window, and the inset.
    static let minimumSide: CGFloat = 320 + 2 * inset

    var body: some View {
        BoloMapViewRepresentable(controller: controller)
            .padding(Self.inset)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.black))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(GraphiteTheme.ring, lineWidth: 1))
            .overlay(alignment: .top) {
                ZoomToast(model: zoomToast)
                    .padding(.top, 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A small label over the map that shows the map zoom for a moment after
/// the player zooms in or out. 100% is one game pixel for each point, the
/// size of Mac Bolo's map.
private struct ZoomToast: View {
    @ObservedObject var model: ZoomToastModel
    @State private var isShowing = false

    /// How long the toast stays before it fades.
    private static let showTime: Duration = .seconds(1)

    var body: some View {
        Group {
            if let notice = model.notice {
                Label {
                    Text(Double(notice.zoom), format: .percent.precision(.fractionLength(0...1)))
                        .monospacedDigit()
                } icon: {
                    Image(systemName: "magnifyingglass")
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(GraphiteTheme.primaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(GraphiteTheme.panel.opacity(0.9)))
                .overlay(Capsule().strokeBorder(GraphiteTheme.ring, lineWidth: 1))
            }
        }
        .opacity(isShowing ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: model.notice) {
            guard model.notice != nil else { return }
            withAnimation(.easeOut(duration: 0.1)) { isShowing = true }
            do {
                try await Task.sleep(for: Self.showTime)
            } catch {
                return
            }
            withAnimation(.easeIn(duration: 0.4)) { isShowing = false }
        }
    }
}

// MARK: - Status column

/// The status instruments, with the Players list below them when the column
/// has room for it.
private struct SideColumn: View {
    let gameState: BoloGameState
    let controller: GSXBoloController
    let scale: CGFloat
    /// True when the column shows the Players list.
    let showsPlayers: Bool

    var body: some View {
        VStack(spacing: GameWindowLayout.gap) {
            StatusSectionsView(gameState: gameState, scale: scale)
            if showsPlayers {
                PlayersCard(gameState: gameState, controller: controller)
                    .frame(maxHeight: .infinity)
            }
        }
        .frame(width: StatusSectionsView.size(scale: scale).width)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Tool rail

/// The builder tools, then the view controls at the bottom of the rail. A
/// short rail does not show the view controls, because the Bolo menu also has
/// them.
private struct ToolRail: View {
    let controller: GSXBoloController
    @ObservedObject var model: BoloMainViewModel

    static let width: CGFloat = 56

    var body: some View {
        ViewThatFits(in: .vertical) {
            rail(showsViewButtons: true)
            rail(showsViewButtons: false)
        }
        .frame(width: Self.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 12).fill(GraphiteTheme.panel))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(GraphiteTheme.ring, lineWidth: 1))
    }

    private func rail(showsViewButtons: Bool) -> some View {
        VStack(spacing: 6) {
            ForEach(BuilderTool.allCases, id: \.self) { tool in
                ToolButton(tool: tool, isSelected: model.builderTool == tool) {
                    controller.builderTool = Int32(tool.rawValue)
                }
            }

            Spacer(minLength: 6)

            if showsViewButtons {
                Rectangle()
                    .fill(GraphiteTheme.ring)
                    .frame(height: 1)
                    .padding(.horizontal, 4)

                RailButton(title: "Zoom In", systemImage: "plus.magnifyingglass") { controller.zoomIn(nil) }
                RailButton(title: "Zoom Out", systemImage: "minus.magnifyingglass") { controller.zoomOut(nil) }
                RailButton(title: "Tank Center", systemImage: "scope") { controller.tankCenter(nil) }
                RailButton(title: "Pill Center", systemImage: "eye") { controller.pillCenter(nil) }
            }
        }
        .padding(6)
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
