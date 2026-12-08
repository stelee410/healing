import AppKit

// 生成应用图标：深色底 + 同心声波光环
let out = CommandLine.arguments[1]
func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let ctx = NSGraphicsContext.current!.cgContext
    let rect = CGRect(x: s * 0.09, y: s * 0.09, width: s * 0.82, height: s * 0.82)
    let path = CGPath(roundedRect: rect, cornerWidth: s * 0.185, cornerHeight: s * 0.185, transform: nil)
    ctx.addPath(path); ctx.clip()
    let cs = CGColorSpaceCreateDeviceRGB()
    let bg = CGGradient(colorsSpace: cs, colors: [CGColor(red: 0.17, green: 0.18, blue: 0.21, alpha: 1),
                                                  CGColor(red: 0.05, green: 0.05, blue: 0.07, alpha: 1)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: s), end: CGPoint(x: 0, y: 0), options: [])
    let c = CGPoint(x: s / 2, y: s / 2)
    let glow = CGGradient(colorsSpace: cs, colors: [CGColor(red: 1, green: 0.78, blue: 0.42, alpha: 0.95),
                                                    CGColor(red: 1, green: 0.6, blue: 0.2, alpha: 0.25),
                                                    CGColor(red: 1, green: 0.6, blue: 0.2, alpha: 0)] as CFArray, locations: [0, 0.4, 1])!
    ctx.drawRadialGradient(glow, startCenter: c, startRadius: 0, endCenter: c, endRadius: s * 0.3, options: [])
    for (i, r) in [0.15, 0.22, 0.29, 0.36].enumerated() {
        ctx.setStrokeColor(i % 2 == 0 ? CGColor(red: 1, green: 0.72, blue: 0.36, alpha: 0.9 - Double(i) * 0.18)
                                      : CGColor(red: 0.42, green: 0.84, blue: 1, alpha: 0.9 - Double(i) * 0.18))
        ctx.setLineWidth(s * 0.014)
        ctx.strokeEllipse(in: CGRect(x: c.x - s * r, y: c.y - s * r, width: s * r * 2, height: s * r * 2))
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try! render(px).write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
}
