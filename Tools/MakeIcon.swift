import AppKit

// 用法：make-icon <输出的 .iconset 目录>
let output = URL(fileURLWithPath: CommandLine.arguments[1])

func draw(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(pixels) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)

    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    NSColor(calibratedWhite: 0.13, alpha: 1).setFill()
    NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186).fill()

    func tile(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ hue: CGFloat) {
        let path = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: 22, yRadius: 22)
        let light = NSColor(calibratedHue: hue, saturation: 0.55, brightness: 1.0, alpha: 1)
        let dark = NSColor(calibratedHue: hue, saturation: 0.85, brightness: 0.62, alpha: 1)
        NSGradient(starting: light, ending: dark)!.draw(in: path, angle: -55)
    }
    tile(172, 172, 396, 680, 0.58)
    tile(586, 488, 266, 364, 0.09)
    tile(586, 298, 266, 172, 0.34)
    tile(586, 172, 140, 108, 0.93)
    tile(744, 172, 108, 108, 0.78)

    let text = NSAttributedString(string: "67", attributes: [
        .font: NSFont.systemFont(ofSize: 250, weight: .heavy),
        .foregroundColor: NSColor.white,
    ])
    let size = text.size()
    text.draw(at: NSPoint(x: 370 - size.width / 2, y: 512 - size.height / 2))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try draw(pixels: base).write(to: output.appendingPathComponent("icon_\(base)x\(base).png"))
    try draw(pixels: base * 2).write(to: output.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
