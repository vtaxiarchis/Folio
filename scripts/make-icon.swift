#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

// Renders the Folio app icon (staggered paper files emerging from a charcoal folio pocket)
// at every size needed for an .icns iconset.
// Usage: swift scripts/make-icon.swift <output.iconset directory>

let cs = CGColorSpaceCreateDeviceRGB()
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: cs, components: [r, g, b, a])! }
func rrect(_ rect: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil) }
func linear(_ ctx: CGContext, _ colors: [CGColor], _ p0: CGPoint, _ p1: CGPoint) {
    let g = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: nil)!
    ctx.drawLinearGradient(g, start: p0, end: p1, options: [])
}
func platePath() -> CGPath { rrect(CGRect(x: 92, y: 92, width: 840, height: 840), 190) }
func roundedPolygon(_ points: [CGPoint], _ radii: [CGFloat]) -> CGPath {
    let path = CGMutablePath()
    let n = points.count
    for i in 0..<n {
        let prev = points[(i - 1 + n) % n]
        let curr = points[i]
        let next = points[(i + 1) % n]
        let r = radii[i]
        let v1 = CGVector(dx: prev.x - curr.x, dy: prev.y - curr.y)
        let l1 = max(hypot(v1.dx, v1.dy), 1)
        let p1 = CGPoint(x: curr.x + v1.dx / l1 * r, y: curr.y + v1.dy / l1 * r)
        if i == 0 { path.move(to: p1) } else { path.addLine(to: p1) }
        path.addArc(tangent1End: curr, tangent2End: next, radius: r)
    }
    path.closeSubpath()
    return path
}
func bars(_ ctx: CGContext, clip: CGPath, bars: [(CGRect, CGColor)]) {
    ctx.saveGState(); ctx.addPath(clip); ctx.clip()
    for (rect, color) in bars {
        ctx.addPath(rrect(rect, min(rect.height, rect.width) / 2))
        ctx.setFillColor(color)
        ctx.fillPath()
    }
    ctx.restoreGState()
}
func drawPlate(_ ctx: CGContext) {
    let plate = platePath()
    ctx.saveGState(); ctx.addPath(plate); ctx.clip()
    linear(ctx, [rgb(1.00, 1.00, 1.00), rgb(0.94, 0.96, 0.99), rgb(0.83, 0.88, 0.95)], CGPoint(x: 512, y: 950), CGPoint(x: 512, y: 80))
    linear(ctx, [rgb(1, 1, 1, 0.55), rgb(1, 1, 1, 0)], CGPoint(x: 512, y: 940), CGPoint(x: 512, y: 620))
    ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(plate); ctx.clip()
    let rimG = CGGradient(colorsSpace: cs, colors: [rgb(0.50, 0.56, 0.66, 0.36), rgb(0.50, 0.56, 0.66, 0.10)] as CFArray, locations: nil)!
    ctx.setStrokeColorSpace(cs)
    ctx.addPath(platePath()); ctx.setLineWidth(5); ctx.replacePathWithStrokedPath(); ctx.clip()
    ctx.drawLinearGradient(rimG, start: CGPoint(x: 512, y: 932), end: CGPoint(x: 512, y: 92), options: [])
    ctx.restoreGState()
}

// Portfolio pocket with a gentle curved opening at the top (x 272...752, y 176...486)
func pocketPath() -> CGPath {
    let xMin: CGFloat = 252, xMax: CGFloat = 772, xMid: CGFloat = 512
    let yMin: CGFloat = 160, yTop: CGFloat = 524, yDip: CGFloat = 482
    let rBL: CGFloat = 64, rBR: CGFloat = 64, rTop: CGFloat = 50
    let path = CGMutablePath()
    path.move(to: CGPoint(x: xMin + rBL, y: yMin))
    path.addLine(to: CGPoint(x: xMax - rBR, y: yMin))
    path.addArc(tangent1End: CGPoint(x: xMax, y: yMin), tangent2End: CGPoint(x: xMax, y: yMin + rBR), radius: rBR)
    path.addLine(to: CGPoint(x: xMax, y: yTop - rTop))
    path.addArc(tangent1End: CGPoint(x: xMax, y: yTop), tangent2End: CGPoint(x: xMax - rTop, y: yTop), radius: rTop)
    path.addLine(to: CGPoint(x: xMid + 112, y: yTop))
    path.addQuadCurve(to: CGPoint(x: xMid - 112, y: yTop), control: CGPoint(x: xMid, y: yDip))
    path.addLine(to: CGPoint(x: xMin + rTop, y: yTop))
    path.addArc(tangent1End: CGPoint(x: xMin, y: yTop), tangent2End: CGPoint(x: xMin, y: yTop - rTop), radius: rTop)
    path.addLine(to: CGPoint(x: xMin, y: yMin + rBL))
    path.addArc(tangent1End: CGPoint(x: xMin, y: yMin), tangent2End: CGPoint(x: xMin + rBL, y: yMin), radius: rBL)
    path.closeSubpath()
    return path
}

// The visible opening lip of the pocket (left-to-right along the top edge).
func pocketOpeningPath() -> CGPath {
    let xMin: CGFloat = 252, xMax: CGFloat = 772, xMid: CGFloat = 512
    let yTop: CGFloat = 524, yDip: CGFloat = 482, rTop: CGFloat = 50
    let path = CGMutablePath()
    path.move(to: CGPoint(x: xMin, y: yTop - rTop))
    path.addArc(tangent1End: CGPoint(x: xMin, y: yTop), tangent2End: CGPoint(x: xMin + rTop, y: yTop), radius: rTop)
    path.addLine(to: CGPoint(x: xMid - 112, y: yTop))
    path.addQuadCurve(to: CGPoint(x: xMid + 112, y: yTop), control: CGPoint(x: xMid, y: yDip))
    path.addLine(to: CGPoint(x: xMax - rTop, y: yTop))
    path.addArc(tangent1End: CGPoint(x: xMax, y: yTop), tangent2End: CGPoint(x: xMax, y: yTop - rTop), radius: rTop)
    return path
}

func drawPocket(_ ctx: CGContext, outlineOnly: Bool) {
    let pocket = pocketPath()
    ctx.saveGState()
    if outlineOnly {
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0, 0, 0, 0.30))
        ctx.addPath(pocket); ctx.setFillColor(rgb(0.105, 0.105, 0.12, 1)); ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(pocket)
        ctx.setStrokeColor(rgb(0.92, 0.92, 0.94, 0.92))
        ctx.setLineWidth(20)
        ctx.setLineJoin(.round)
        ctx.strokePath()
    } else {
        ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 38, color: rgb(0.05, 0.08, 0.14, 0.34))
        ctx.addPath(pocket); ctx.setFillColor(rgb(0.38, 0.40, 0.47, 1)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState(); ctx.addPath(pocket); ctx.clip()
        linear(ctx, [rgb(0.56, 0.58, 0.66, 1), rgb(0.42, 0.44, 0.52, 1), rgb(0.29, 0.31, 0.38, 1)], CGPoint(x: 512, y: 524), CGPoint(x: 512, y: 160))
        // subtle top sheen
        linear(ctx, [rgb(1, 1, 1, 0.16), rgb(1, 1, 1, 0)], CGPoint(x: 512, y: 508), CGPoint(x: 512, y: 390))
        // subtle bottom shade
        linear(ctx, [rgb(0, 0, 0, 0), rgb(0, 0, 0, 0.16)], CGPoint(x: 512, y: 296), CGPoint(x: 512, y: 160))
        // soft inner shadow tucked just inside the opening lip
        let opening = pocketOpeningPath()
        for (width, alpha) in [(30.0, 0.035), (20.0, 0.055), (12.0, 0.085), (6.0, 0.12)] {
            ctx.addPath(opening)
            ctx.setStrokeColor(rgb(0, 0, 0, alpha))
            ctx.setLineWidth(width)
            ctx.setLineJoin(.round)
            ctx.strokePath()
        }
        ctx.restoreGState()
        // outline
        ctx.addPath(pocket)
        ctx.setStrokeColor(rgb(0.94, 0.95, 0.98, 0.78))
        ctx.setLineWidth(6)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        // small minimal embossed label bar
        let labelBar = rrect(CGRect(x: 452, y: 230, width: 120, height: 15), 7.5)
        ctx.saveGState(); ctx.addPath(labelBar); ctx.clip()
        linear(ctx, [rgb(0.55, 0.80, 1.00, 1), rgb(0.10, 0.44, 0.95, 1)], CGPoint(x: 452, y: 237.5), CGPoint(x: 572, y: 237.5))
        ctx.restoreGState()
    }
}

func page(_ ctx: CGContext, rect: CGRect, radius: CGFloat, angleDegrees: CGFloat, pivot: CGPoint, grad: [CGColor], alpha: CGFloat = 1, shadow: CGFloat = 0.40, outline: (CGColor, CGFloat)? = nil, barColor: CGColor? = nil) {
    ctx.saveGState()
    ctx.translateBy(x: pivot.x, y: pivot.y)
    ctx.rotate(by: angleDegrees * .pi / 180)
    let path = rrect(rect, radius)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0, 0, 0, shadow))
    ctx.addPath(path); ctx.setFillColor(grad[0].copy(alpha: alpha)!); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(path); ctx.clip()
    linear(ctx, grad.map { $0.copy(alpha: alpha)! }, CGPoint(x: rect.midX, y: rect.maxY), CGPoint(x: rect.midX, y: rect.minY))
    ctx.restoreGState()
    if let (color, width) = outline {
        ctx.addPath(path); ctx.setStrokeColor(color); ctx.setLineWidth(width); ctx.setLineJoin(.round); ctx.strokePath()
    }
    if let barColor {
        bars(ctx, clip: path, bars: [
            (CGRect(x: rect.minX + 48, y: rect.maxY - 118, width: 148, height: 18), barColor),
            (CGRect(x: rect.minX + 48, y: rect.maxY - 158, width: 112, height: 18), barColor.copy(alpha: barColor.alpha * 0.8)!),
            (CGRect(x: rect.minX + 48, y: rect.maxY - 198, width: 130, height: 18), barColor.copy(alpha: barColor.alpha * 0.62)!),
        ])
    }
    ctx.restoreGState()
}

func drawFolioFiles(_ ctx: CGContext, blueFile: Bool = false, outlineOnly: Bool = false) {
    drawPlate(ctx)
    let pivot = CGPoint(x: 512, y: 330)
    if outlineOnly {
        // Fan of outlined files emerging from the pocket
        let leftRect = CGRect(x: -118, y: 0, width: 236, height: 396)
        let rightRect = CGRect(x: -118, y: 0, width: 236, height: 396)
        let centerRect = CGRect(x: -128, y: 12, width: 256, height: 424)
        page(ctx, rect: leftRect, radius: 34, angleDegrees: 14, pivot: pivot, grad: [rgb(1,1,1,0.045), rgb(1,1,1,0.045), rgb(1,1,1,0.045)], shadow: 0.26, outline: (rgb(0.92,0.92,0.94,0.54), 18))
        page(ctx, rect: rightRect, radius: 34, angleDegrees: -14, pivot: pivot, grad: [rgb(1,1,1,0.045), rgb(1,1,1,0.045), rgb(1,1,1,0.045)], shadow: 0.26, outline: (rgb(0.92,0.92,0.94,0.42), 18))
        page(ctx, rect: centerRect, radius: 36, angleDegrees: 0, pivot: pivot, grad: [rgb(1,1,1,0.05), rgb(1,1,1,0.05), rgb(1,1,1,0.05)], shadow: 0.30, outline: (rgb(0.94,0.94,0.96,0.95), 20), barColor: rgb(0.92,0.92,0.94,0.50))
        drawPocket(ctx, outlineOnly: true)
        return
    }

    // Side files behind
    let sideGradA = [rgb(0.82, 0.82, 0.86, 1), rgb(0.60, 0.60, 0.65, 1), rgb(0.42, 0.42, 0.47, 1)]
    let sideGradB = [rgb(0.73, 0.73, 0.78, 1), rgb(0.52, 0.52, 0.57, 1), rgb(0.36, 0.36, 0.41, 1)]
    let leftRect = CGRect(x: -118, y: 0, width: 236, height: 396)
    let rightRect = CGRect(x: -118, y: 0, width: 236, height: 400)
    page(ctx, rect: leftRect, radius: 34, angleDegrees: 14, pivot: pivot, grad: sideGradA, shadow: 0.38, outline: (rgb(1, 1, 1, 0.18), 2.5))
    page(ctx, rect: rightRect, radius: 34, angleDegrees: -14, pivot: pivot, grad: sideGradB, shadow: 0.38, outline: (rgb(1, 1, 1, 0.14), 2.5))

    // Center file
    let centerRect = CGRect(x: -128, y: 12, width: 256, height: 424)
    let centerGrad: [CGColor]
    let barColor: CGColor
    if blueFile {
        centerGrad = [rgb(0.52, 0.77, 1.0, 1), rgb(0.22, 0.58, 1.0, 1), rgb(0.07, 0.40, 0.93, 1)]
        barColor = rgb(1, 1, 1, 0.52)
    } else {
        centerGrad = [rgb(0.98, 0.98, 0.99, 1), rgb(0.87, 0.875, 0.895, 1), rgb(0.74, 0.745, 0.77, 1)]
        barColor = rgb(0.20, 0.20, 0.22, 0.14)
    }
    page(ctx, rect: centerRect, radius: 36, angleDegrees: 0, pivot: pivot, grad: centerGrad, shadow: 0.44, outline: (rgb(1, 1, 1, blueFile ? 0.28 : 0.30), 3), barColor: barColor)
    if blueFile {
        // extra soft highlight on blue file
        ctx.saveGState()
        ctx.addPath(rrect(CGRect(x: 512 - 128, y: 330 + 12, width: 256, height: 424), 36)); ctx.clip()
        linear(ctx, [rgb(1, 1, 1, 0.22), rgb(1, 1, 1, 0)], CGPoint(x: 512, y: 760), CGPoint(x: 512, y: 560))
        ctx.restoreGState()
    }

    drawPocket(ctx, outlineOnly: false)
}

// Alternative: staggered upright sheets peeking out of the pocket
func drawStaggered(_ ctx: CGContext) {
    drawPlate(ctx)
    // Enlarge the whole mark uniformly to 704 px tall (68 px top and bottom margins
    // inside the plate), keeping its original proportions and bottom anchored.
    ctx.saveGState()
    ctx.translateBy(x: 512, y: 160)
    ctx.scaleBy(x: 704.0 / 622.0, y: 704.0 / 622.0)
    ctx.translateBy(x: -512, y: -160)
    // Back-left sheet
    let a = CGRect(x: 282, y: 340, width: 236, height: 376)
    let b = CGRect(x: 506, y: 340, width: 236, height: 396)
    func upright(_ rect: CGRect, radius: CGFloat, grad: [CGColor], shadow: CGFloat, outline: CGColor, bar: CGColor?) {
        let path = rrect(rect, radius)
        ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0, 0, 0, shadow)); ctx.addPath(path); ctx.setFillColor(grad[0]); ctx.fillPath(); ctx.restoreGState()
        ctx.saveGState(); ctx.addPath(path); ctx.clip(); linear(ctx, grad, CGPoint(x: rect.midX, y: rect.maxY), CGPoint(x: rect.midX, y: rect.minY)); ctx.restoreGState()
        ctx.addPath(path); ctx.setStrokeColor(outline); ctx.setLineWidth(3); ctx.setLineJoin(.round); ctx.strokePath()
        if let bar {
            bars(ctx, clip: path, bars: [
                (CGRect(x: rect.minX + 50, y: rect.maxY - 146, width: 140, height: 18), bar),
                (CGRect(x: rect.minX + 50, y: rect.maxY - 188, width: 104, height: 18), bar.copy(alpha: bar.alpha * 0.8)!),
            ])
        }
    }
    upright(a, radius: 38, grad: [rgb(0.56, 0.56, 0.61, 1), rgb(0.41, 0.41, 0.46, 1), rgb(0.28, 0.28, 0.33, 1)], shadow: 0.36, outline: rgb(1, 1, 1, 0.14), bar: nil)
    upright(b, radius: 38, grad: [rgb(0.78, 0.78, 0.82, 1), rgb(0.60, 0.60, 0.65, 1), rgb(0.44, 0.44, 0.49, 1)], shadow: 0.36, outline: rgb(1, 1, 1, 0.16), bar: nil)
    // Front center sheet with folded top-right corner
    let x0: CGFloat = 370, x1: CGFloat = 654, y0: CGFloat = 356, y1: CGFloat = 782, fold: CGFloat = 88
    let cPath = roundedPolygon(
        [CGPoint(x: x0, y: y1), CGPoint(x: x1 - fold, y: y1), CGPoint(x: x1, y: y1 - fold), CGPoint(x: x1, y: y0), CGPoint(x: x0, y: y0)],
        [38, 12, 12, 38, 38]
    )
    ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 32, color: rgb(0.10, 0.16, 0.26, 0.38)); ctx.addPath(cPath); ctx.setFillColor(rgb(0.97, 0.97, 0.98, 1)); ctx.fillPath(); ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(cPath); ctx.clip()
    linear(ctx, [rgb(0.99, 0.99, 1.00, 1), rgb(0.90, 0.915, 0.94, 1), rgb(0.80, 0.82, 0.86, 1)], CGPoint(x: 512, y: y1), CGPoint(x: 512, y: y0))
    ctx.restoreGState()
    ctx.addPath(cPath); ctx.setStrokeColor(rgb(0.66, 0.72, 0.80, 0.85)); ctx.setLineWidth(4); ctx.setLineJoin(.round); ctx.strokePath()
    bars(ctx, clip: cPath, bars: [
        (CGRect(x: 428, y: 582, width: 168, height: 18), rgb(0.20, 0.20, 0.22, 0.15)),
        (CGRect(x: 450, y: 542, width: 124, height: 18), rgb(0.20, 0.20, 0.22, 0.12)),
    ])
    // folded flap
    let flap = CGMutablePath()
    flap.move(to: CGPoint(x: x1 - fold, y: y1)); flap.addLine(to: CGPoint(x: x1, y: y1 - fold)); flap.addLine(to: CGPoint(x: x1 - fold, y: y1 - fold)); flap.closeSubpath()
    ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: -5), blur: 10, color: rgb(0.02, 0.25, 0.65, 0.35)); ctx.addPath(flap); ctx.setFillColor(rgb(0.22, 0.55, 0.98, 1)); ctx.fillPath(); ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(flap); ctx.clip()
    linear(ctx, [rgb(0.58, 0.81, 1.00, 1), rgb(0.10, 0.44, 0.95, 1)], CGPoint(x: x1 - fold, y: y1 - fold), CGPoint(x: x1, y: y1 - fold))
    ctx.restoreGState()

    drawPocket(ctx, outlineOnly: false)
    ctx.restoreGState()
}


func draw(into ctx: CGContext, pixelSize: CGFloat) {
    let scale = pixelSize / 1024.0
    ctx.scaleBy(x: scale, y: scale)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    drawStaggered(ctx)
}

let arguments = CommandLine.arguments
guard arguments.count > 1 else {
    FileHandle.standardError.write("usage: make-icon.swift <output.iconset>\n".data(using: .utf8)!)
    exit(1)
}
let outputDirectory = URL(fileURLWithPath: arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

let entries: [(name: String, pixels: Int)] = [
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

for entry in entries {
    let pixels = CGFloat(entry.pixels)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: entry.pixels,
        pixelsHigh: entry.pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { fatalError("could not allocate bitmap") }
    rep.size = NSSize(width: pixels, height: pixels)

    NSGraphicsContext.saveGraphicsState()
    guard let graphicsContext = NSGraphicsContext(bitmapImageRep: rep) else { fatalError("no graphics context") }
    NSGraphicsContext.current = graphicsContext
    let cgContext = graphicsContext.cgContext
    cgContext.clear(CGRect(x: 0, y: 0, width: pixels, height: pixels))
    draw(into: cgContext, pixelSize: pixels)
    NSGraphicsContext.restoreGraphicsState()

    guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("could not encode PNG") }
    try png.write(to: outputDirectory.appendingPathComponent(entry.name))
}

print("Rendered \(entries.count) icon files into \(outputDirectory.path)")
