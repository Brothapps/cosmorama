import AppKit
// Draws the app icon: a black hole and a planet. Usage: swift icon.swift out.iconset
let out = CommandLine.arguments[1]; try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
func draw(_ px: Int) -> Data {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); let c = NSGraphicsContext.current!.cgContext; c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    func rgb(_ a: CGFloat, _ b: CGFloat, _ d: CGFloat) -> NSColor { NSColor(srgbRed: a, green: b, blue: d, alpha: 1) }
    let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186); body.addClip()
    NSGradient(colors: [rgb(0.03, 0.03, 0.09), rgb(0.12, 0.08, 0.30)])!.draw(in: body, angle: 90)
    // Black hole with its disk, and a planet
    func glow(_ c: NSColor, _ b: CGFloat) { let s = NSShadow(); s.shadowColor = c; s.shadowBlurRadius = b * CGFloat(px) / 1024; s.set() }
    c.saveGState(); c.translateBy(x: 480, y: 470); c.rotate(by: 0.32)
    func disk() { for (k, col) in [rgb(1, 0.17, 0.20), rgb(1, 0.48, 0.10), rgb(1, 0.82, 0.14), rgb(1, 0.95, 0.80)].enumerated() { let w = 330 - CGFloat(k) * 34, p = NSBezierPath(ovalIn: NSRect(x: -w, y: -w * 0.27, width: w * 2, height: w * 0.54)); p.lineWidth = 34; col.setStroke(); p.stroke() } }
    c.saveGState(); glow(rgb(1, 0.4, 0.1), 90); disk(); c.restoreGState()
    c.saveGState(); glow(rgb(1, 0.6, 0.2), 60); let h = NSBezierPath(ovalIn: NSRect(x: -158, y: -158, width: 316, height: 316)); h.lineWidth = 22; rgb(1, 0.86, 0.62).setStroke(); h.stroke(); NSColor.black.setFill(); h.fill(); c.restoreGState()
    c.saveGState(); NSBezierPath(rect: NSRect(x: -500, y: -500, width: 1000, height: 500)).addClip(); disk(); c.restoreGState(); c.restoreGState()
    let b = rgb(0.10, 0.66, 0.95); c.saveGState(); glow(b, 50); b.setFill(); let q = NSBezierPath(ovalIn: NSRect(x: 672, y: 660, width: 150, height: 150)); q.fill(); c.restoreGState(); NSGradient(colors: [b.blended(withFraction: 0.5, of: .white)!, b, b.blended(withFraction: 0.45, of: .black)!])!.draw(in: q, relativeCenterPosition: NSPoint(x: -0.4, y: -0.4))
    return r.representation(using: .png, properties: [:])!
}
for s in [16, 32, 128, 256, 512] { try! draw(s).write(to: URL(fileURLWithPath: "\(out)/icon_\(s)x\(s).png")); try! draw(s * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(s)x\(s)@2x.png")) }
