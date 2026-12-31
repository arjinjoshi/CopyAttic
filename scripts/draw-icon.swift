// Draws CopyAttic's icon: copies stacked like cards under a lit attic roof.
// Run with: swift scripts/draw-icon.swift design/AppIcon.icon/Assets
import AppKit

let folder = URL(filePath: CommandLine.arguments[1])
let side = 1_024.0

func color(_ hex: UInt32, _ alpha: Double = 1) -> CGColor {
    CGColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: alpha)
}

func layer(_ name: String, _ draw: (CGContext) -> Void) {
    let context = CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // Measured from the top left, like every design tool.
    context.translateBy(x: 0, y: side)
    context.scaleBy(x: 1, y: -1)
    draw(context)
    let data = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    try! data.write(to: folder.appending(path: name + ".png"))
}

func gradient(_ context: CGContext, _ colors: [CGColor], from: CGPoint, to: CGPoint) {
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
    context.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func card(_ context: CGContext, _ rect: CGRect, _ radius: Double, _ colors: [CGColor]) {
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: 10), blur: 30, color: color(0x12081F, 0.5))
    context.addPath(path)
    context.setFillColor(colors[0])
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(path)
    context.clip()
    gradient(context, colors, from: CGPoint(x: rect.midX, y: rect.minY), to: CGPoint(x: rect.midX, y: rect.maxY))
    context.restoreGState()
}

layer("glow") { context in
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [color(0xFFB347, 0.75), color(0xF08A3C, 0.28), color(0xF08A3C, 0)] as CFArray, locations: [0, 0.5, 1])!
    context.drawRadialGradient(gradient, startCenter: CGPoint(x: 512, y: 440), startRadius: 0,
                               endCenter: CGPoint(x: 512, y: 440), endRadius: 470, options: [])
}

layer("back-cards") { context in
    card(context, CGRect(x: 352, y: 372, width: 320, height: 300), 40, [color(0xC9566B), color(0xA83F5C)])
    card(context, CGRect(x: 316, y: 446, width: 392, height: 300), 44, [color(0xF59A5B), color(0xE57B42)])
}

layer("front-card") { context in
    card(context, CGRect(x: 276, y: 528, width: 472, height: 316), 50, [color(0xFFFBF2), color(0xFFE9C9)])
    context.setLineCap(.round)
    context.setLineWidth(38)
    context.setStrokeColor(color(0x3A2850))
    for (y, end) in [(624.0, 650.0), (706.0, 586.0)] {
        context.move(to: CGPoint(x: 372, y: y))
        context.addLine(to: CGPoint(x: end, y: y))
        context.strokePath()
    }
}

layer("roof") { context in
    let roof = CGMutablePath()
    roof.move(to: CGPoint(x: 170, y: 498))
    roof.addLine(to: CGPoint(x: 512, y: 206))
    roof.addLine(to: CGPoint(x: 854, y: 498))
    let outline = roof.copy(strokingWithWidth: 92, lineCap: .round, lineJoin: .round, miterLimit: 10)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: 14), blur: 36, color: color(0x12081F, 0.55))
    context.addPath(outline)
    context.setFillColor(color(0xF6A93B))
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(outline)
    context.clip()
    gradient(context, [color(0xFFD27A), color(0xF29A2E)], from: CGPoint(x: 512, y: 170), to: CGPoint(x: 512, y: 540))
    context.restoreGState()
}
