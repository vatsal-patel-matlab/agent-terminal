// Draws the app icon. Run: swift scripts/make-icon.swift <folder.iconset>
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])

func rgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

/// Coordinates are for a 1024 x 1024 canvas.
func draw() {
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: rgb(0x090B12), ending: rgb(0x252B47))!.draw(in: tile, angle: 90)
    NSColor.white.withAlphaComponent(0.14).setStroke()
    tile.lineWidth = 6
    tile.stroke()

    let prompt = NSBezierPath()
    prompt.move(to: NSPoint(x: 262, y: 650))
    prompt.line(to: NSPoint(x: 400, y: 512))
    prompt.line(to: NSPoint(x: 262, y: 374))
    prompt.lineWidth = 78
    prompt.lineCapStyle = .round
    prompt.lineJoinStyle = .round
    rgb(0xF1F4FA).setStroke()
    prompt.stroke()

    let bars: [(x: CGFloat, height: CGFloat, color: Int)] = [
        (546, 200, 0x6FA8FF), (654, 400, 0x8B9CFF), (762, 280, 0xC792FF),
    ]
    for bar in bars {
        rgb(bar.color).setFill()
        let rect = NSRect(x: bar.x - 37, y: 512 - bar.height / 2, width: 74, height: bar.height)
        NSBezierPath(roundedRect: rect, xRadius: 37, yRadius: 37).fill()
    }
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        draw()
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try image.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
