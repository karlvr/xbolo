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
                // Builder tools (vertical strip on left)
                BuilderToolStripRepresentable(controller: controller)
                    .frame(width: 32)

                // Game map (Metal/SpriteKit rendering)
                BoloMapViewRepresentable(controller: controller)
                    .frame(minWidth: 300, minHeight: 300)

                // Status panel (pixel-perfect reproduction of original Bolo layout)
                StatusPanelView(gameState: gameState)
            }

            // Message ticker
            MessageTickerView(gameState: gameState)
        }
    }
}

// MARK: - Builder Tool Strip

/// Wraps the NSMatrix builder tool selector for the left side of the game window.
struct BuilderToolStripRepresentable: NSViewRepresentable {
    let controller: GSXBoloController

    func makeNSView(context: Context) -> NSView {
        return controller.builderToolView
    }

    func updateNSView(_ nsView: NSView, context: Context) {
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
