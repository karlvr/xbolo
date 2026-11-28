// Draws the background picture of the XBolo disk image, at 1x and 2x, into
// scripts/dmg/. Run it after the design changes, and commit the pictures:
//   swift scripts/dmg/make-background.swift
//
// The picture fills the disk image's window, which scripts/dmg/settings.py
// sizes and arranges. It has the name and the tagline at the top, a green
// arrow from the app to Applications, and the instruction at the bottom.
// Finder keeps a window with a background picture in the light appearance,
// also in Dark Mode, so the picture is for the light appearance only.
import AppKit

let folder = URL(filePath: #filePath).deletingLastPathComponent()

/// The window's size, and the centres of the icons, in points from the top
/// left. They must match `window_rect` and `icon_locations` in settings.py.
let windowSize = CGSize(width: 660, height: 400)
let appCentre = CGPoint(x: 165, y: 190)
let applicationsCentre = CGPoint(x: 495, y: 190)
let iconSize: CGFloat = 128

/// Returns the colour of a hex RGB value.
func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

// A pale grass colour, so that the silver tank of the icon stands out, and the
// green of the game's grass for the arrow.
let background = color(0xEEF2E6)
let text = color(0x1B2016)
let secondary = color(0x434A3B)
let muted = color(0x626A58)
let green = color(0x3F7D20)

/// Draws `string` centred in the window, with its top at `top`.
func drawCentred(_ string: String, top: CGFloat, font: NSFont, color: NSColor, tracking: CGFloat = 0) {
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    let attributed = NSAttributedString(
        string: string,
        attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph, .kern: tracking])
    attributed.draw(in: CGRect(x: 0, y: top, width: windowSize.width, height: font.pointSize * 1.6))
}

/// Returns the picture, `scale` pixels to the point.
func picture(scale: CGFloat) -> NSBitmapImageRep {
    let pixelsWide = Int(windowSize.width * scale)
    let pixelsHigh = Int(windowSize.height * scale)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixelsWide, pixelsHigh: pixelsHigh, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
        bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    // Points from the top left, as Finder places the icons.
    context.translateBy(x: 0, y: CGFloat(pixelsHigh))
    context.scaleBy(x: scale, y: -scale)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)

    background.setFill()
    CGRect(origin: .zero, size: windowSize).fill()

    // A soft green light from the top.
    let glow = NSGradient(colors: [green.withAlphaComponent(0.13), green.withAlphaComponent(0)])!
    glow.draw(
        fromCenter: CGPoint(x: windowSize.width / 2, y: -40), radius: 0,
        toCenter: CGPoint(x: windowSize.width / 2, y: -40), radius: 330, options: [])

    // The name and the tagline.
    drawCentred("XBolo", top: 30, font: .systemFont(ofSize: 30, weight: .bold), color: text, tracking: -0.4)
    drawCentred(
        "A clone of Bolo, the classic tank warfare game", top: 74,
        font: .systemFont(ofSize: 13, weight: .medium), color: muted)

    // The arrow from the app to Applications: a low, even arc between the
    // two icons, with a head that follows the arc's last direction.
    let start = CGPoint(x: appCentre.x + iconSize / 2 + 26, y: appCentre.y)
    let end = CGPoint(x: applicationsCentre.x - iconSize / 2 - 26, y: applicationsCentre.y)
    let rise: CGFloat = 19
    let reach = (end.x - start.x) / 3
    let control1 = CGPoint(x: start.x + reach, y: start.y - rise)
    let control2 = CGPoint(x: end.x - reach, y: end.y - rise)
    let arrow = NSBezierPath()
    arrow.move(to: start)
    arrow.curve(to: end, controlPoint1: control1, controlPoint2: control2)
    let angle = atan2(end.y - control2.y, end.x - control2.x)
    func wing(_ side: CGFloat) -> CGPoint {
        let direction = angle + .pi - side * .pi / 5.5
        return CGPoint(x: end.x + 14 * cos(direction), y: end.y + 14 * sin(direction))
    }
    // One stroke through the tip, so the head's corner is round.
    arrow.move(to: wing(-1))
    arrow.line(to: end)
    arrow.line(to: wing(1))
    arrow.lineWidth = 3
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    green.withAlphaComponent(0.8).setStroke()
    arrow.stroke()

    // The instruction, under the icons' names.
    drawCentred(
        "Drag XBolo into Applications to install it.", top: 330, font: .systemFont(ofSize: 15, weight: .medium),
        color: secondary)

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

for (scale, name) in [(1.0, "background.png"), (2.0, "background@2x.png")] {
    let data = picture(scale: scale).representation(using: .png, properties: [:])!
    try data.write(to: folder.appending(path: name))
    print("Wrote scripts/dmg/\(name)")
}
