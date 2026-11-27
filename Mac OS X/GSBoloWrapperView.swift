import Cocoa

@objc class GSBoloWrapperView: NSView, GSBoloViewProtocol {
    @objc var boloController: GSXBoloController!
    private var wrapped: (NSView & GSBoloViewProtocol)?
    private var scrollView: NSScrollView?
    private var boundsChangeObserver: NSObjectProtocol?
    /// The zoom to apply to each new map view.
    private var zoomFactor: CGFloat = 1

    /// The map view that takes the keys that control the tank.
    @objc var keyView: NSView? {
        return wrapped
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        postsFrameChangedNotifications = true
        boundsChangeObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: self, queue: nil
        ) { [weak self] _ in
            self?.boundsDidChange()
        }
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        postsFrameChangedNotifications = true
        boundsChangeObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: self, queue: nil
        ) { [weak self] _ in
            self?.boundsDidChange()
        }
    }

    deinit {
        if let observer = boundsChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func createWrappedView() {
        if let existing = wrapped {
            (existing as NSView).removeFromSuperview()
            GSBoloViews.removeView(existing)
            wrapped = nil
            scrollView = nil
        }

        if #available(macOS 10.13, *), GSBoloMTKView.canUseMetal() {
            let mtkView = GSBoloMTKView(frame: bounds)
            mtkView.boloController = boloController
            addSubview(mtkView)
            wrapped = mtkView
        }

        if wrapped == nil {
            let skView = GSBoloSKView(frame: bounds)
            skView.boloController = boloController
            addSubview(skView)
            wrapped = skView
        }

        if let w = wrapped {
            GSBoloViews.addView(w)
        }
    }

    private func boundsDidChange() {
        if let sv = scrollView {
            sv.frame = bounds
        } else {
            (wrapped as? NSView)?.frame = bounds
        }
    }

    // MARK: - GSBoloViewProtocol

    func reset() {
        createWrappedView()
        wrapped?.reset()
        wrapped?.zoom(to: zoomFactor)
    }

    func refresh() {
        wrapped?.refresh()
    }

    func scroll(by delta: CGPoint) {
        wrapped?.scroll(by: delta)
    }

    func scroll(toGamePoint point: Vec2f) {
        wrapped?.scroll(toGamePoint: point)
    }

    func zoom(to zoom: CGFloat) {
        zoomFactor = zoom
        wrapped?.zoom(to: zoom)
    }

    func tankCenter() {
        wrapped?.tankCenter()
    }

    func nextPillCenter() {
        wrapped?.nextPillCenter()
    }
}
