#if DEBUG
import AppKit

/// A view that draws its own content into an image. Use this for a view that
/// `NSView.cacheDisplay(in:to:)` cannot capture, such as a Metal view.
protocol DebugSnapshotProviding: NSView {
    /// Returns an image of the current content of the view, or nil when the
    /// view does not have content to draw.
    func debugSnapshotImage() -> CGImage?
}

/// Writes an image and a layout description of each visible window to a folder.
/// Use it to check the user interface from a shell, without the macOS screen
/// recording permission.
///
/// Debug builds only. Call `start()` once at launch. Then post the Darwin
/// notification `com.gengasw.xbolo.snapshot`, for example with
/// `notifyutil -p com.gengasw.xbolo.snapshot`. For each visible window, the
/// snapshotter writes:
/// - `<number> <title>.png`: the window at its backing scale, including the
///   title bar where AppKit can draw it
/// - `<number> <title>.txt`: the view hierarchy, with frames in window points
///   from the top-left corner
///
/// It writes `snapshot.txt` last. That file has the time and the names of the
/// files of this snapshot, so a script can wait for it. The snapshotter does
/// not delete files. A file from an earlier snapshot stays until a window with
/// the same number and title replaces it.
///
/// The folder is the `XBoloSnapshotDirectory` user default, or
/// "XBolo Snapshots" in the temporary folder when the default is not set.
final class DebugSnapshotter {
    static let shared = DebugSnapshotter()

    /// The name of the Darwin notification that starts a snapshot.
    static let notificationName = "com.gengasw.xbolo.snapshot"

    private var isStarted = false

    private init() {}

    /// Starts to listen for the snapshot notification. A second call does not
    /// do anything.
    func start() {
        guard !isStarted else { return }
        isStarted = true

        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            { _, _, _, _, _ in
                DispatchQueue.main.async { DebugSnapshotter.shared.writeSnapshot() }
            },
            Self.notificationName as CFString,
            nil,
            .deliverImmediately
        )
        NSLog("XBolo snapshots: post %@ to write snapshots to %@", Self.notificationName, directory.path)
    }

    /// Writes the files for all visible windows. Call it on the main thread.
    func writeSnapshot() {
        let directory = self.directory
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            NSLog("XBolo snapshots: cannot make %@: %@", directory.path, error.localizedDescription)
            return
        }

        let windows = NSApp.windows
            .filter { $0.isVisible && $0.contentView != nil }
            .sorted { $0.orderedIndex < $1.orderedIndex }

        var fileNames: [String] = []
        for (index, window) in windows.enumerated() {
            let baseName = String(format: "%02d ", index + 1) + fileNameTitle(of: window)

            if let png = pngData(of: window) {
                let name = baseName + ".png"
                if write(png, named: name, in: directory) {
                    fileNames.append(name)
                }
            }

            let name = baseName + ".txt"
            if write(Data(layoutDescription(of: window).utf8), named: name, in: directory) {
                fileNames.append(name)
            }
        }

        let summary = "Snapshot at \(ISO8601DateFormatter().string(from: Date()))\n"
            + fileNames.joined(separator: "\n") + "\n"
        _ = write(Data(summary.utf8), named: "snapshot.txt", in: directory)
    }

    // MARK: - Files

    private var directory: URL {
        if let path = UserDefaults.standard.string(forKey: "XBoloSnapshotDirectory"), !path.isEmpty {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.temporaryDirectory.appendingPathComponent("XBolo Snapshots", isDirectory: true)
    }

    private func fileNameTitle(of window: NSWindow) -> String {
        let title = window.title.isEmpty ? String(describing: type(of: window)) : window.title
        return title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
    }

    private func write(_ data: Data, named name: String, in directory: URL) -> Bool {
        do {
            try data.write(to: directory.appendingPathComponent(name), options: .atomic)
            return true
        } catch {
            NSLog("XBolo snapshots: cannot write %@: %@", name, error.localizedDescription)
            return false
        }
    }

    // MARK: - Image

    /// Returns a PNG of the window frame view, with the content of each
    /// `DebugSnapshotProviding` view drawn in its place.
    private func pngData(of window: NSWindow) -> Data? {
        guard let root = rootView(of: window) else { return nil }
        let bounds = root.bounds
        guard let rep = root.bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        root.cacheDisplay(in: bounds, to: rep)
        drawSnapshotProviders(in: root, onto: rep)
        return rep.representation(using: .png, properties: [:])
    }

    private func drawSnapshotProviders(in root: NSView, onto rep: NSBitmapImageRep) {
        let providers = root.debugDescendants.compactMap { $0 as? DebugSnapshotProviding }
        guard !providers.isEmpty, let context = NSGraphicsContext(bitmapImageRep: rep) else { return }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        for view in providers where !view.isHiddenOrHasHiddenAncestor {
            guard let image = view.debugSnapshotImage() else { continue }
            var rect = root.convert(view.bounds, from: view)
            rect.origin.x -= root.bounds.minX
            rect.origin.y -= root.bounds.minY
            if root.isFlipped {
                rect.origin.y = root.bounds.height - rect.maxY
            }
            NSImage(cgImage: image, size: rect.size).draw(in: rect)
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    // MARK: - Layout description

    private func layoutDescription(of window: NSWindow) -> String {
        var lines = [
            "Window \"\(window.title)\" \(type(of: window)) frame \(describe(window.frame)) scale \(window.backingScaleFactor)",
            "Frames are in window points from the top-left corner.",
            "First responder: \(window.firstResponder.map { String(describing: type(of: $0)) } ?? "none")",
        ]
        if let root = rootView(of: window) {
            describe(root, in: root, depth: 0, into: &lines)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private func describe(_ view: NSView, in root: NSView, depth: Int, into lines: inout [String]) {
        guard !view.isHidden else { return }
        var rect = root.convert(view.bounds, from: view)
        if !root.isFlipped {
            rect.origin.y = root.bounds.height - rect.maxY
        }
        var line = String(repeating: "  ", count: depth) + "\(type(of: view)) \(describe(rect))"
        let details = self.details(of: view)
        if !details.isEmpty {
            line += " " + details.joined(separator: " ")
        }
        lines.append(line)

        for subview in view.subviews {
            describe(subview, in: root, depth: depth + 1, into: &lines)
        }
    }

    /// Returns the state of a control that matters for layout checks. It does
    /// not return the value of a secure text field.
    private func details(of view: NSView) -> [String] {
        var details: [String] = []
        switch view {
        case is NSSecureTextField:
            details.append("secure")
        case let field as NSTextField:
            details.append("text=\"\(field.stringValue)\"")
        case let popUp as NSPopUpButton:
            details.append("selected=\"\(popUp.titleOfSelectedItem ?? "")\"")
        case let button as NSButton:
            details.append("title=\"\(button.title)\" state=\(button.state.rawValue)")
        case let slider as NSSlider:
            details.append("value=\(slider.doubleValue) range=\(slider.minValue)...\(slider.maxValue) ticks=\(slider.numberOfTickMarks)")
        default:
            break
        }
        if let control = view as? NSControl, !control.isEnabled {
            details.append("disabled")
        }
        return details
    }

    private func describe(_ rect: NSRect) -> String {
        func number(_ value: CGFloat) -> String {
            let rounded = (value * 2).rounded() / 2
            return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
        }
        return "(\(number(rect.minX)), \(number(rect.minY)), \(number(rect.width))x\(number(rect.height)))"
    }

    /// Returns the frame view of the window, which also draws the title bar,
    /// or the content view when the window does not have a frame view.
    private func rootView(of window: NSWindow) -> NSView? {
        guard let contentView = window.contentView else { return nil }
        return contentView.superview ?? contentView
    }
}

private extension NSView {
    /// All the views below this view, in depth-first order.
    var debugDescendants: [NSView] {
        subviews.flatMap { [$0] + $0.debugDescendants }
    }
}
#endif
