import SwiftUI

/// Root SwiftUI view that composes the unified Bolo window layout:
/// - Left: game map view
/// - Right: status panel (icons + inventory bars)
/// - Bottom: message ticker
struct BoloMainView: View {
    let controller: GSXBoloController
    @ObservedObject var gameState = BoloGameState.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                // Game map (Metal/SpriteKit rendering)
                BoloMapViewRepresentable(controller: controller)
                    .frame(minWidth: 300, minHeight: 300)

                // Divider between map and status
                Rectangle()
                    .fill(Color(white: 0.25))
                    .frame(width: 1)

                // Status panel
                StatusPanelView(gameState: gameState)
            }

            // Divider above ticker
            Rectangle()
                .fill(Color(white: 0.25))
                .frame(height: 1)

            // Message ticker
            MessageTickerView(gameState: gameState)
        }
        .background(Color(nsColor: NSColor(white: 0.12, alpha: 1)))
    }
}

// MARK: - Helper to create NSHostingView from ObjC

@objc class BoloMainViewHost: NSObject {
    /// Creates the NSHostingView wrapping the unified Bolo layout.
    /// Called from GSXBoloController.awakeFromNib.
    @objc static func createHostingView(controller: GSXBoloController) -> NSView {
        let mainView = BoloMainView(controller: controller)
        let hostingView = NSHostingView(rootView: mainView)
        return hostingView
    }
}
