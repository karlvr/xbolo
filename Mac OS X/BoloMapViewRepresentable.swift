import SwiftUI

/// Wraps the existing GSBoloWrapperView (Metal/SpriteKit game renderer) for use in SwiftUI.
struct BoloMapViewRepresentable: NSViewRepresentable {
    let controller: GSXBoloController

    func makeNSView(context: Context) -> GSBoloWrapperView {
        let view = GSBoloWrapperView(frame: .zero)
        view.boloController = controller
        // Replace the controller's boloView with this new instance
        controller.boloView = view
        return view
    }

    func updateNSView(_ nsView: GSBoloWrapperView, context: Context) {
        // No dynamic updates needed — the game engine drives rendering
    }
}
