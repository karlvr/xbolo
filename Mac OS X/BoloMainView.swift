import SwiftUI

/// The layout choices for the game window that the player can change.
final class BoloMainViewModel: ObservableObject {
    /// True when the game window shows the status panel on the right.
    @Published var showsStatus = true
}

/// The content of the game window, in the layout of the original Bolo:
/// - Left: builder tool buttons
/// - Middle: game map
/// - Right: status panel (icons and inventory bars), when the player shows it
/// - Bottom: message ticker
struct BoloMainView: View {
    let controller: GSXBoloController
    @ObservedObject var model: BoloMainViewModel
    // The subviews observe the game state. This view does not, so that game
    // updates do not update the map and builder tool views.
    let gameState = BoloGameState.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                BuilderToolStripRepresentable(matrix: controller.builderToolMatrix)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background(StatusPanelView.chromeColor)

                BoloMapViewRepresentable(controller: controller)
                    .frame(minWidth: 300, maxWidth: .infinity, minHeight: 300, maxHeight: .infinity)

                if model.showsStatus {
                    StatusPanelView(gameState: gameState)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .background(StatusPanelView.chromeColor)
                }
            }

            MessageTickerView(gameState: gameState)
        }
    }

    /// Returns a hosting view for the game window content. The hosting view
    /// sets only a minimum size, so that the player can make the window larger.
    static func makeHostingView(controller: GSXBoloController, model: BoloMainViewModel) -> NSView {
        let hostingView = NSHostingView(rootView: BoloMainView(controller: controller, model: model))
        hostingView.sizingOptions = [.minSize]
        return hostingView
    }
}

// MARK: - Builder Tool Strip

/// Shows the builder tool buttons as a vertical strip at the size of the buttons.
struct BuilderToolStripRepresentable: NSViewRepresentable {
    let matrix: NSMatrix

    func makeNSView(context: Context) -> NSMatrix {
        return matrix
    }

    func updateNSView(_ nsView: NSMatrix, context: Context) {
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSMatrix, context: Context) -> CGSize? {
        // Use the cell layout, because SwiftUI sets the frame of the view.
        let rows = CGFloat(nsView.numberOfRows)
        let columns = CGFloat(nsView.numberOfColumns)
        let cellSize = nsView.cellSize
        let spacing = nsView.intercellSpacing
        return CGSize(
            width: columns * cellSize.width + max(columns - 1, 0) * spacing.width,
            height: rows * cellSize.height + max(rows - 1, 0) * spacing.height
        )
    }
}
