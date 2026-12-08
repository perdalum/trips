// Draws the Trips map icon as a PNG at any pixel size:
//
//   swift Tools/make-icon.swift 1024 Resources/icon-1024.png
//
// The artwork is laid out in an 824x824 design box (the size macOS uses for a
// 1024pt icon: ~10% padding on each side for the drop shadow), with y running
// downwards, and scaled to whatever pixel size is requested. Everything is
// vector, so each iconset size is rendered directly instead of being resampled.
import AppKit
import Foundation

// MARK: - Arguments

let arguments = CommandLine.arguments
guard arguments.count == 3, let pixelSize = Double(arguments[1]) else {
    FileHandle.standardError.write(Data("usage: make-icon.swift <pixels> <out.png>\n".utf8))
    exit(2)
}

let outputPath = arguments[2]
let canvas = pixelSize
let design = 824.0
let artInset = (canvas - canvas * (design / 1024.0)) / 2
let scale = (canvas - artInset * 2) / design

/// Design coordinates (824 box, y down) -> AppKit coordinates (y up).
func point(_ x: Double, _ y: Double) -> NSPoint {
    NSPoint(x: artInset + x * scale, y: artInset + (design - y) * scale)
}

func rect(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> NSRect {
    NSRect(
        x: artInset + x * scale,
        y: artInset + (design - y - height) * scale,
        width: width * scale,
        height: height * scale
    )
}

func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, radius: Double) -> NSBezierPath {
    NSBezierPath(
        roundedRect: rect(x, y, width, height),
        xRadius: radius * scale,
        yRadius: radius * scale
    )
}

// MARK: - Bitmap

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(pixelSize),
    pixelsHigh: Int(pixelSize),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    FileHandle.standardError.write(Data("could not create bitmap\n".utf8))
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current?.shouldAntialias = true
NSGraphicsContext.current?.imageInterpolation = .high

// MARK: - Background (rounded square + shadow)

let square = box(0, 0, design, design, radius: 185)

let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.30)
shadow.shadowBlurRadius = 26 * scale
shadow.shadowOffset = NSSize(width: 0, height: -12 * scale)
shadow.set()

// A coastal street map, with a coral pin as the focal point.
func color(_ r: Double, _ g: Double, _ b: Double) -> NSColor {
    NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
}

color(0.91, 0.91, 0.79).setFill()
square.fill()
NSShadow().set()
NSGraphicsContext.saveGraphicsState()
square.addClip()

func path(_ points: [(Double, Double)]) -> NSBezierPath {
    let line = NSBezierPath()
    for (index, coordinate) in points.enumerated() {
        let p = point(coordinate.0, coordinate.1)
        if index == 0 { line.move(to: p) } else { line.line(to: p) }
    }
    return line
}
func fill(_ points: [(Double, Double)], _ ink: NSColor) {
    let shape = path(points)
    shape.close()
    ink.setFill()
    shape.fill()
}
func stroke(_ points: [(Double, Double)], _ width: Double, _ ink: NSColor) {
    let road = path(points)
    road.lineWidth = width * scale
    road.lineJoinStyle = .round
    road.lineCapStyle = .round
    ink.setStroke()
    road.stroke()
}

fill([(0,0),(326,0),(268,155),(78,262),(0,218)], color(0.43,0.68,0.46))
fill([(628,0),(824,0),(824,332),(576,245)], color(0.63,0.77,0.52))
fill([(0,469),(169,510),(262,824),(0,824)], color(0.62,0.76,0.54))
fill([(-30,334),(75,309),(260,380),(369,497),(558,547),(694,666),(850,695),
      (850,790),(645,750),(505,625),(326,575),(211,457),(66,397),(-30,431)], color(0.22,0.61,0.72))
if pixelSize > 32 {
    for x in [65.0,235,681] {
        stroke([(x,-10),(x-34,185),(x+34,307)], 13, .white)
    }
    stroke([(0,708),(285,626),(390,653)], 13, .white)
    stroke([(650,350),(790,410),(880,403)], 13, .white)
}
let highway = [(-35.0,738.0),(192,565),(322,337),(519,248),(856,158)]
stroke(highway, 52, color(0.79,0.64,0.40))
stroke(highway, 33, color(1,0.94,0.73))
let pin = NSBezierPath()
pin.move(to: point(485,548))
pin.curve(to: point(345,315), controlPoint1: point(450,504), controlPoint2: point(345,400))
pin.curve(to: point(625,315), controlPoint1: point(345,127), controlPoint2: point(625,127))
pin.curve(to: point(485,548), controlPoint1: point(625,400), controlPoint2: point(520,505))
pin.close()
color(0.72,0.19,0.12).setStroke()
pin.lineWidth = 14 * scale
pin.stroke()
color(0.95,0.32,0.21).setFill()
pin.fill()
NSColor.white.setFill()
NSBezierPath(ovalIn: rect(433,258,104,104)).fill()

NSGraphicsContext.restoreGraphicsState()   // map clip
NSGraphicsContext.restoreGraphicsState()   // bitmap context

// MARK: - Write

guard let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("could not encode png\n".utf8))
    exit(1)
}

do {
    try png.write(to: URL(fileURLWithPath: outputPath))
} catch {
    FileHandle.standardError.write(Data("write failed: \(error.localizedDescription)\n".utf8))
    exit(1)
}
