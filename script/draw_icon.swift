import AppKit

// Draw the orbital mark at each native icon resolution.
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let amber = NSColor(srgbRed: 1, green: 0.51, blue: 0.19, alpha: 1)
let cream = NSColor(srgbRed: 1, green: 0.94, blue: 0.77, alpha: 1)
let shade = NSColor(srgbRed: 0.045, green: 0.044, blue: 0.08, alpha: 1)
for dimension in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let px = dimension * factor
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = context
        let g = context.cgContext
        g.scaleBy(x: CGFloat(px)/1024, y: CGFloat(px)/1024)
        g.translateBy(x: 512, y: 512)
        let box = NSBezierPath(roundedRect: CGRect(x: -414, y: -414, width: 828, height: 828),
                               xRadius: 188, yRadius: 188)
        g.setShadow(offset: CGSize(width: 0, height: -12), blur: 20, color: NSColor.black.withAlphaComponent(0.25).cgColor)
        shade.setFill()
        box.fill()
        g.setShadow(offset: .zero, blur: 0)
        box.addClip()
        NSGradient(colors: [NSColor(srgbRed: 0.27, green: 0.18, blue: 0.17, alpha: 1), shade, .black])!
            .draw(in: box, angle: -75)
        NSColor.white.withAlphaComponent(0.18).setStroke()
        box.lineWidth = 9
        box.stroke()
        g.saveGState()
        g.rotate(by: 0.53)
        let ring = NSBezierPath(ovalIn: CGRect(x: -385, y: -117, width: 770, height: 234))
        amber.setStroke()
        g.setShadow(offset: .zero, blur: 58, color: amber.cgColor)
        ring.lineWidth = dimension <= 32 ? 37 : 24
        ring.stroke()
        ring.lineWidth = 6
        cream.setStroke()
        ring.stroke()
        g.restoreGState()
        let star = NSBezierPath()
        for i in 0..<4 {
            let angle = Double(i) * .pi/2
            func at(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: (x*cos(angle)-y*sin(angle))*278, y: (y*cos(angle)+x*sin(angle))*345)
            }
            if i == 0 { star.move(to: at(0, -1)) }
            star.curve(to: at(1, 0), controlPoint1: at(0.16, -0.24), controlPoint2: at(0.24, -0.16))
        }
        star.close()
        g.setShadow(offset: .zero, blur: 65, color: amber.cgColor)
        cream.setFill()
        star.fill()
        NSGradient(colors: [amber, cream, .white])!.draw(in: star, angle: 70)
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        let file = "icon_\(dimension)x\(dimension)" + (factor == 1 ? "" : "@2x") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(file))
    }
}
