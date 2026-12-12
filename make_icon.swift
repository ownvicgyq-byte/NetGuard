import AppKit
import CoreGraphics

let outDir = CommandLine.arguments[1]
let sizes = [16, 32, 64, 128, 256, 512, 1024]

func drawIcon(size: Int) -> NSImage {
    let s = CGFloat(size)
    let img = NSImage(size: NSSize(width: s, height: s))
    img.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        img.unlockFocus()
        return img
    }

    // Rounded squircle background
    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = s * 0.22
    let bgPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    let colors = [
        NSColor(calibratedRed: 0.05, green: 0.11, blue: 0.16, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.03, green: 0.22, blue: 0.24, alpha: 1.0).cgColor
    ] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])

    // Subtle radar rings
    let center = CGPoint(x: s * 0.5, y: s * 0.5)
    for rFactor in [0.16, 0.27, 0.37] as [CGFloat] {
        ctx.setStrokeColor(NSColor(calibratedRed: 0.18, green: 0.85, blue: 0.55, alpha: 0.22).cgColor)
        ctx.setLineWidth(max(1.0, s * 0.012))
        ctx.addArc(center: center, radius: s * rFactor, startAngle: 0, endAngle: .pi * 2, clockwise: false)
        ctx.strokePath()
    }

    // Shield silhouette
    let shield = CGMutablePath()
    shield.move(to: CGPoint(x: s * 0.50, y: s * 0.78))
    shield.addLine(to: CGPoint(x: s * 0.72, y: s * 0.69))
    shield.addLine(to: CGPoint(x: s * 0.70, y: s * 0.44))
    shield.addQuadCurve(to: CGPoint(x: s * 0.50, y: s * 0.22), control: CGPoint(x: s * 0.66, y: s * 0.29))
    shield.addQuadCurve(to: CGPoint(x: s * 0.30, y: s * 0.44), control: CGPoint(x: s * 0.34, y: s * 0.29))
    shield.addLine(to: CGPoint(x: s * 0.28, y: s * 0.69))
    shield.closeSubpath()

    ctx.setFillColor(NSColor(calibratedRed: 0.14, green: 0.84, blue: 0.50, alpha: 0.22).cgColor)
    ctx.addPath(shield)
    ctx.fillPath()

    ctx.setStrokeColor(NSColor(calibratedRed: 0.22, green: 0.92, blue: 0.58, alpha: 0.95).cgColor)
    ctx.setLineWidth(max(1.5, s * 0.032))
    ctx.setLineJoin(.round)
    ctx.addPath(shield)
    ctx.strokePath()

    // Glowing center status dot
    ctx.setFillColor(NSColor(calibratedRed: 0.28, green: 0.96, blue: 0.62, alpha: 1.0).cgColor)
    ctx.addArc(center: CGPoint(x: s * 0.5, y: s * 0.51), radius: s * 0.075, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.fillPath()

    ctx.restoreGState()

    // Outer subtle border
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.16).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.014))
    ctx.addPath(bgPath)
    ctx.strokePath()

    img.unlockFocus()
    return img
}

let map: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (name, sz) in map {
    let img = drawIcon(size: sz)
    if let tiff = img.tiffRepresentation,
       let rep = NSBitmapImageRep(data: tiff),
       let png = rep.representation(using: .png, properties: [:]) {
        try! png.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
    }
}
