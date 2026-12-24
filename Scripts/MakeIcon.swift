// Draws the app icon and packs it into an .icns file.
// Usage: MakeIcon <output.icns> [preview.png]
import AppKit
import CoreImage

guard (2...3).contains(CommandLine.arguments.count) else {
    FileHandle.standardError.write(Data("Usage: MakeIcon <output.icns> [preview.png]\n".utf8))
    exit(1)
}

let side = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    let parts = [hex >> 16, hex >> 8, hex].map { CGFloat($0 & 0xFF) / 255 }
    return CGColor(colorSpace: space, components: parts + [alpha])!
}

func newContext(_ side: Int) -> CGContext {
    CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
}

/// The metrics as bars in the panel's own colors, their lower part under a sheet of frosted glass.
/// Laid out on Apple's 1024 pt icon grid.
func drawIcon() -> CGImage {
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
    let glass = CGRect(x: 100, y: 100, width: 824, height: 392)
    let everything = CGRect(x: 0, y: 0, width: side, height: side)

    func fade(_ colors: [CGColor], from top: CGFloat, to bottom: CGFloat, in context: CGContext) {
        let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom), options: [])
    }

    // What lies under the glass. It fills the whole canvas, so the blur has no edge to pick up.
    let under = newContext(side)
    under.setFillColor(color(0xF1F4F8))
    under.fill(everything)
    fade([color(0xFFFFFF), color(0xE9EEF4)], from: tile.maxY, to: tile.minY, in: under)
    let bars: [(color: UInt32, height: CGFloat)] = [
        (0x0A6CFF, 390), (0x7A3DF0, 560), (0x00A884, 470), (0xF08A00, 610),
    ]
    let width: CGFloat = 112, gap: CGFloat = 44
    let left = tile.midX - (width * CGFloat(bars.count) + gap * CGFloat(bars.count - 1)) / 2
    for (index, bar) in bars.enumerated() {
        let rect = CGRect(x: left + (width + gap) * CGFloat(index), y: 204, width: width, height: bar.height)
        under.addPath(CGPath(roundedRect: rect, cornerWidth: 30, cornerHeight: 30, transform: nil))
        under.setFillColor(color(bar.color))
        under.fillPath()
    }
    let sharp = under.makeImage()!
    let blurred = CIContext().createCGImage(
        CIImage(cgImage: sharp).clampedToExtent().applyingGaussianBlur(sigma: 30).cropped(to: everything),
        from: everything
    )!

    let context = newContext(side)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.28))
    context.addPath(tilePath)
    context.setFillColor(color(0xFFFFFF))
    context.fillPath()
    context.restoreGState()

    context.addPath(tilePath)
    context.clip()
    context.draw(sharp, in: everything)

    // The sheet's shadow on what is above it, then the sheet and its lit edge.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: 6), blur: 34, color: color(0x0B2340, 0.30))
    context.setFillColor(color(0xFFFFFF))
    context.fill(glass)
    context.restoreGState()
    context.saveGState()
    context.clip(to: glass)
    context.draw(blurred, in: everything)
    fade([color(0xFFFFFF, 0.42), color(0xFFFFFF, 0.16)], from: glass.maxY, to: glass.minY, in: context)
    context.restoreGState()
    context.setFillColor(color(0xFFFFFF, 0.95))
    context.fill(CGRect(x: glass.minX, y: glass.maxY - 7, width: glass.width, height: 7))
    return context.makeImage()!
}

let icon = drawIcon()

func png(_ size: Int) -> Data {
    let context = newContext(size)
    context.interpolationQuality = .high
    context.draw(icon, in: CGRect(x: 0, y: 0, width: size, height: size))
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

func chunk(_ type: String, _ content: Data) -> Data {
    var length = UInt32(content.count + 8).bigEndian
    return Data(type.utf8) + Data(bytes: &length, count: 4) + content
}

let sizes = [("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128), ("ic08", 256), ("ic09", 512), ("ic10", 1024)]
let images = sizes.reduce(Data()) { $0 + chunk($1.0, png($1.1)) }
try chunk("icns", images).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
if CommandLine.arguments.count == 3 {
    try png(512).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
}
