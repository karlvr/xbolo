import AppKit

/// The plus pointer that the player aims with over the map, at the size of
/// the map.
///
/// The pointer is 16 pixels of pixel art for a map at one game pixel for
/// each point. At a larger map zoom, the pointer grows with the map, so it
/// stays in proportion with the map squares, and its pixels stay sharp.
/// Below a zoom of 1, the pointer keeps its size, so that it stays easy to
/// see. The hot spot is the centre of the plus.
enum GameCursor {
    /// The side of the pointer art, in game pixels.
    private static let side: CGFloat = 16
    /// The backing scales that each pointer has an image for.
    private static let backingScales: [CGFloat] = [1, 2]

    private static var cursors: [CGFloat: NSCursor] = [:]

    /// The pointer art, at one image pixel for each game pixel.
    private static let pixelArt: CGImage? = {
        guard let image = NSImage(named: "Cursor") else { return nil }
        let representation = image.representations.first { $0.pixelsWide == Int(side) } ?? image.representations.first
        var rect = NSRect(x: 0, y: 0, width: side, height: side)
        return representation?.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }()

    /// Returns the pointer for a map at `zoom`, where 1 is one game pixel for
    /// each point. Call it on the main thread.
    static func cursor(forZoom zoom: CGFloat) -> NSCursor {
        let scale = max(1, zoom)
        if let cursor = cursors[scale] {
            return cursor
        }
        let cursor = makeCursor(scale: scale)
        cursors[scale] = cursor
        return cursor
    }

    private static func makeCursor(scale: CGFloat) -> NSCursor {
        let size = NSSize(width: side * scale, height: side * scale)
        let image = NSImage(size: size)
        if let art = pixelArt, let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) {
            for backingScale in backingScales {
                let pixels = Int((size.width * backingScale).rounded())
                guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                              bytesPerRow: 0, space: colorSpace,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
                context.interpolationQuality = .none
                context.draw(art, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
                guard let scaled = context.makeImage() else { continue }
                let representation = NSBitmapImageRep(cgImage: scaled)
                representation.size = size
                image.addRepresentation(representation)
            }
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: size.width / 2, y: size.height / 2))
    }
}
