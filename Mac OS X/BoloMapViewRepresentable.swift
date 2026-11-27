import SwiftUI

/// Wraps the existing GSBoloWrapperView (Metal/SpriteKit game renderer) for use in SwiftUI.
struct BoloMapViewRepresentable: NSViewRepresentable {
    let controller: GSXBoloController

    func makeNSView(context: Context) -> GSBoloWrapperView {
        let view = GSBoloWrapperView(frame: .zero)
        view.boloController = controller
        // Round the corners of the map inside its frame. A SwiftUI clip shape
        // does not clip the Metal layer, so the view clips itself.
        view.wantsLayer = true
        view.layer?.cornerRadius = 8
        view.layer?.masksToBounds = true
        // Replace the controller's boloView with this new instance
        controller.boloView = view
        return view
    }

    func updateNSView(_ nsView: GSBoloWrapperView, context: Context) {
        // No dynamic updates needed — the game engine drives rendering
    }
}
