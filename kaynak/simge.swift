import AppKit

// Uygulama simgesini çizer: swift simge.swift hedef.iconset
let hedef = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: hedef, withIntermediateDirectories: true)
for nokta in [16, 32, 128, 256, 512] {
    for kat in [1, 2] {
        let p = nokta * kat, b = CGFloat(p)
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: p, pixelsHigh: p, bitsPerSample: 8, samplesPerPixel: 4,
                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
        let kutu = NSRect(x: b * 0.1, y: b * 0.1, width: b * 0.8, height: b * 0.8)
        NSColor(srgbRed: 0.486, green: 0.137, blue: 0.137, alpha: 1).setFill()
        NSBezierPath(roundedRect: kutu, xRadius: b * 0.18, yRadius: b * 0.18).fill()
        let ayar = NSImage.SymbolConfiguration(pointSize: b * 0.4, weight: .light)
            .applying(.init(paletteColors: [NSColor(srgbRed: 0.98, green: 0.95, blue: 0.9, alpha: 1)]))
        let s = NSImage(systemSymbolName: "book", accessibilityDescription: nil)!.withSymbolConfiguration(ayar)!
        let en = b * 0.54, boy = en * s.size.height / s.size.width
        s.draw(in: NSRect(x: (b - en) / 2, y: (b - boy) / 2, width: en, height: boy))
        try r.representation(using: .png, properties: [:])!
            .write(to: hedef.appendingPathComponent("icon_\(nokta)x\(nokta)\(kat == 2 ? "@2x" : "").png"))
    }
}
