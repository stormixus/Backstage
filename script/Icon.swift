import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for points in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                       samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                       bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x: CGFloat(n)/1024, y: CGFloat(n)/1024)
        let rect = NSRect(x: 92, y: 92, width: 840, height: 840)
        let tile = NSBezierPath(roundedRect: rect, xRadius: 192, yRadius: 192)
        NSGradient(colors: [NSColor(srgbRed: 0.16, green: 0.12, blue: 0.55, alpha: 1), .systemIndigo, .systemBlue])!.draw(in: tile, angle: 60)
        for (i,color) in [NSColor.systemTeal, .cyan, .white].enumerated() {
            let y = CGFloat(344 + i*164)
            let path = NSBezierPath()
            path.move(to: NSPoint(x: 512,y: y+126))
            path.line(to: NSPoint(x: 764,y: y))
            path.line(to: NSPoint(x: 512,y: y-126))
            path.line(to: NSPoint(x: 260,y: y))
            path.close()
            path.lineWidth = 42
            path.lineJoinStyle = .round
            color.set()
            ctx.setShadow(offset: CGSize(width: 0,height: -18), blur: 32, color: NSColor.black.withAlphaComponent(0.35).cgColor)
            path.stroke()
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            path.fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "icon_\(points)x\(points)\(suffix).png"))
    }
}
