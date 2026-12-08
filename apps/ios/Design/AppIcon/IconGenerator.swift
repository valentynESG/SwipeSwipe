// Swipe Swipe app icon generator. The master geometry is defined here once and written both as an
// editable SVG (outlined shapes, no fonts) and as opaque sRGB PNGs, so the two always match.
//
// Build and run on a Mac (no third-party tools):
//   xcrun --sdk macosx swiftc -O apps/ios/Design/AppIcon/IconGenerator.swift -o "$TMPDIR/icon-generator"
//   "$TMPDIR/icon-generator" <layout: double|single> <output directory>
// Output: AppIcon-<layout>.svg, AppIcon-<layout>-1024.png, AppIcon-<layout>-60.png and a 6x nearest-
// neighbor enlargement of the 60 px render (AppIcon-<layout>-60-zoom.png) for side-by-side review.
//
// The lettering is original: monoline strokes with round caps on a simple grid, outlined into paths.
// No font file or system typeface is embedded in the artwork.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: Palette (sRGB)

struct Swatch {
    let hex: String
    var cgColor: CGColor {
        let value = UInt32(hex, radix: 16) ?? 0
        let r = CGFloat((value >> 16) & 0xFF) / 255
        let g = CGFloat((value >> 8) & 0xFF) / 255
        let b = CGFloat(value & 0xFF) / 255
        return CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [r, g, b, 1])!
    }
}

let background = Swatch(hex: "0E0E0E")
let deepPurple = Swatch(hex: "5A2DB8")
let mint = Swatch(hex: "46F2AE")
let white = Swatch(hex: "F7F5FF")

// MARK: Geometry helpers (SVG space: 1024 × 1024, y down)

let canvas: CGFloat = 1024

func ellipsePoints(center: CGPoint, rx: CGFloat, ry: CGFloat, from start: CGFloat, to end: CGFloat, steps: Int = 96)
    -> [CGPoint]
{
    // Angles in degrees, mathematical orientation (counterclockwise, y up); converted to y down.
    (0...steps).map { step in
        let angle = (start + (end - start) * CGFloat(step) / CGFloat(steps)) * .pi / 180
        return CGPoint(x: center.x + rx * cos(angle), y: center.y - ry * sin(angle))
    }
}

func polyline(_ points: [CGPoint]) -> CGPath {
    let path = CGMutablePath()
    path.addLines(between: points)
    return path
}

func roundStroke(_ path: CGPath, width: CGFloat) -> CGPath {
    path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10)
}

/// A rounded rectangle centered at `center`, rotated by `degrees` (negative leans left).
func card(center: CGPoint, size: CGSize, radius: CGFloat, degrees: CGFloat) -> (CGPath, CGAffineTransform) {
    var transform = CGAffineTransform(translationX: center.x, y: center.y)
        .rotated(by: degrees * .pi / 180)
    let rect = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: &transform)
    return (path, transform)
}

// MARK: Lettering

/// One word of the original monoline lettering. Units: cap height 1, baseline 0, y up; returned as
/// outlined paths in SVG space with the baseline at `baseline` and the word centered on `centerX`.
struct Lettering {
    static let stroke: CGFloat = 0.22
    static let xHeight: CGFloat = 0.80
    /// The e crossbar is thinner, so the counter stays open at small sizes.
    static let crossbar: CGFloat = 0.12
    static let descender: CGFloat = 0.30
    static let gap: CGFloat = 0.13

    /// Centerline strokes and filled dots of one glyph, in glyph units (x from 0, y up), and its width.
    static func glyph(_ character: Character) -> (strokes: [[CGPoint]], dots: [(CGPoint, CGFloat)], width: CGFloat, thin: [[CGPoint]]) {
        let t = stroke
        let h = t / 2
        switch character {
        case "S":
            let width: CGFloat = 0.66
            let rx = width / 2 - h
            let r = (1 - t) / 4
            let upper = CGPoint(x: width / 2, y: h + 3 * r)
            let lower = CGPoint(x: width / 2, y: h + r)
            func up(_ points: [CGPoint]) -> [CGPoint] { points.map { CGPoint(x: $0.x, y: -$0.y) } }
            // ellipsePoints works y down; flip to y up here so both halves share one convention.
            let top = up(ellipsePoints(center: CGPoint(x: upper.x, y: -upper.y), rx: rx, ry: r, from: 28, to: 270))
            let bottom = up(ellipsePoints(center: CGPoint(x: lower.x, y: -lower.y), rx: rx, ry: r, from: 90, to: -152))
            return ([top + bottom.dropFirst()], [], width, [])
        case "w":
            let width: CGFloat = 0.98
            return (
                [[
                    CGPoint(x: h, y: xHeight - h), CGPoint(x: width * 0.27, y: h),
                    CGPoint(x: width / 2, y: xHeight * 0.66), CGPoint(x: width * 0.73, y: h),
                    CGPoint(x: width - h, y: xHeight - h),
                ]], [], width, []
            )
        case "i":
            return ([[CGPoint(x: h, y: h), CGPoint(x: h, y: xHeight - h)]], [(CGPoint(x: h, y: xHeight + 0.2), t * 0.62)], t, [])
        case "p":
            let width: CGFloat = 0.64
            let bowl = ellipsePoints(
                center: CGPoint(x: width / 2, y: -xHeight / 2), rx: width / 2 - h, ry: (xHeight - t) / 2, from: 0,
                to: 360
            ).map { CGPoint(x: $0.x, y: -$0.y) }
            return ([[CGPoint(x: h, y: xHeight - h), CGPoint(x: h, y: -descender + h)], bowl], [], width, [])
        case "e":
            let width: CGFloat = 0.68
            let ring = ellipsePoints(
                center: CGPoint(x: width / 2, y: -xHeight / 2), rx: width / 2 - h, ry: (xHeight - t) / 2, from: 0,
                to: 318
            ).map { CGPoint(x: $0.x, y: -$0.y) }
            return ([ring], [], width, [[CGPoint(x: h, y: xHeight / 2 + 0.02), CGPoint(x: width - h, y: xHeight / 2 + 0.02)]])
        default:
            return ([], [], 0.35, [])
        }
    }

    static func width(_ word: String) -> CGFloat {
        let widths = word.map { glyph($0).width }
        return widths.reduce(0, +) + gap * CGFloat(max(0, widths.count - 1))
    }

    /// The outlined word, in SVG space.
    static func path(_ word: String, capHeight: CGFloat, centerX: CGFloat, baseline: CGFloat) -> CGPath {
        let result = CGMutablePath()
        var x = centerX - width(word) * capHeight / 2
        for character in word {
            let glyph = glyph(character)
            func place(_ point: CGPoint) -> CGPoint {
                CGPoint(x: x + point.x * capHeight, y: baseline - point.y * capHeight)
            }
            for stroke in glyph.strokes where stroke.count > 1 {
                result.addPath(roundStroke(polyline(stroke.map(place)), width: Self.stroke * capHeight))
            }
            for stroke in glyph.thin where stroke.count > 1 {
                result.addPath(roundStroke(polyline(stroke.map(place)), width: crossbar * capHeight))
            }
            for (center, radius) in glyph.dots {
                let c = place(center)
                let r = radius * capHeight
                result.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            }
            x += (glyph.width + gap) * capHeight
        }
        return result
    }
}

// MARK: Composition

struct Layer {
    let path: CGPath
    let color: Swatch
    let evenOdd: Bool
}

enum Layout: String {
    case double
    case single
}

func composition(_ layout: Layout) -> [Layer] {
    // The cards: a deep purple rear card leaning right, a mint front card leaning left, as if just swiped.
    let cardsCenterY: CGFloat = layout == .double ? 300 : 370
    let scale: CGFloat = layout == .double ? 0.86 : 1.06
    let cardSize = CGSize(width: 300 * scale, height: 360 * scale)
    let radius = 40 * scale
    let (rear, _) = card(
        center: CGPoint(x: 566, y: cardsCenterY + 4 * scale), size: cardSize, radius: radius, degrees: 9)
    let (front, frontTransform) = card(
        center: CGPoint(x: 470, y: cardsCenterY + 14 * scale), size: cardSize, radius: radius, degrees: -11)

    // The front card's photo cutout: a sun and two mountains, removed with the even-odd rule.
    let w = cardSize.width
    let h = cardSize.height
    let inset = 42 * scale
    let floor = h / 2 - inset
    let left = -w / 2 + inset
    let right = w / 2 - inset
    let cutout = CGMutablePath()
    cutout.addPath(front)
    let transform = frontTransform
    let mountains = CGMutablePath()
    mountains.addLines(between: [
        CGPoint(x: left, y: floor),
        CGPoint(x: left + (right - left) * 0.34, y: floor - h * 0.36),
        CGPoint(x: left + (right - left) * 0.52, y: floor - h * 0.20),
        CGPoint(x: left + (right - left) * 0.72, y: floor - h * 0.44),
        CGPoint(x: right, y: floor),
    ])
    mountains.closeSubpath()
    cutout.addPath(mountains, transform: transform)
    let sun = 30 * scale
    cutout.addEllipse(
        in: CGRect(x: left + 18 * scale, y: -h / 2 + inset + 6 * scale, width: 2 * sun, height: 2 * sun),
        transform: transform)

    var layers = [
        Layer(path: CGPath(rect: CGRect(x: 0, y: 0, width: canvas, height: canvas), transform: nil), color: background, evenOdd: false),
        Layer(path: rear, color: deepPurple, evenOdd: false),
        // A thin background-colored halo separates the cards at small sizes.
        Layer(path: roundStroke(front, width: 18 * scale), color: background, evenOdd: false),
        Layer(path: cutout, color: mint, evenOdd: true),
    ]

    switch layout {
    case .double:
        let cap: CGFloat = 136
        layers.append(Layer(path: Lettering.path("Swipe", capHeight: cap, centerX: 512, baseline: 668), color: white, evenOdd: false))
        layers.append(Layer(path: Lettering.path("Swipe", capHeight: cap, centerX: 512, baseline: 884), color: mint, evenOdd: false))
    case .single:
        let cap: CGFloat = 104
        let space = 0.42 * cap
        let first = Lettering.width("Swipe") * cap
        let total = 2 * first + space
        let start = 512 - total / 2
        layers.append(
            Layer(path: Lettering.path("Swipe", capHeight: cap, centerX: start + first / 2, baseline: 812), color: white, evenOdd: false))
        layers.append(
            Layer(path: Lettering.path("Swipe", capHeight: cap, centerX: start + first + space + first / 2, baseline: 812), color: mint, evenOdd: false))
    }
    return layers
}

// MARK: Output

func svgPathData(_ path: CGPath) -> String {
    var parts: [String] = []
    func f(_ value: CGFloat) -> String { String(format: "%.2f", value) }
    path.applyWithBlock { element in
        let points = element.pointee.points
        switch element.pointee.type {
        case .moveToPoint: parts.append("M\(f(points[0].x)) \(f(points[0].y))")
        case .addLineToPoint: parts.append("L\(f(points[0].x)) \(f(points[0].y))")
        case .addQuadCurveToPoint:
            parts.append("Q\(f(points[0].x)) \(f(points[0].y)) \(f(points[1].x)) \(f(points[1].y))")
        case .addCurveToPoint:
            parts.append(
                "C\(f(points[0].x)) \(f(points[0].y)) \(f(points[1].x)) \(f(points[1].y)) \(f(points[2].x)) \(f(points[2].y))")
        case .closeSubpath: parts.append("Z")
        @unknown default: break
        }
    }
    return parts.joined(separator: " ")
}

func writeSVG(_ layers: [Layer], to url: URL) throws {
    var lines = [
        #"<?xml version="1.0" encoding="UTF-8"?>"#,
        #"<!-- Swipe Swipe app icon master. Generated by IconGenerator.swift; edit the geometry there or here. -->"#,
        #"<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">"#,
    ]
    let names = ["background", "rear-card", "front-card-halo", "front-card", "name-line-1", "name-line-2"]
    for (index, layer) in layers.enumerated() {
        let rule = layer.evenOdd ? #" fill-rule="evenodd""# : ""
        let id = index < names.count ? names[index] : "layer-\(index)"
        lines.append(##"  <path id="\##(id)" fill="#\##(layer.color.hex)"\##(rule) d="\##(svgPathData(layer.path))"/>"##)
    }
    lines.append("</svg>")
    try lines.joined(separator: "\n").appending("\n").write(to: url, atomically: false, encoding: .utf8)
}

func render(_ layers: [Layer], pixels: Int) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.interpolationQuality = .high
    context.setShouldAntialias(true)
    let factor = CGFloat(pixels) / canvas
    // SVG space (y down) into the bitmap.
    context.translateBy(x: 0, y: CGFloat(pixels))
    context.scaleBy(x: factor, y: -factor)
    for layer in layers {
        context.addPath(layer.path)
        context.setFillColor(layer.color.cgColor)
        context.fillPath(using: layer.evenOdd ? .evenOdd : .winding)
    }
    return context.makeImage()!
}

func enlarge(_ image: CGImage, by factor: Int) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let size = image.width * factor
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.interpolationQuality = .none
    context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    return context.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
}

let arguments = CommandLine.arguments
guard arguments.count == 3, let layout = Layout(rawValue: arguments[1]) else {
    FileHandle.standardError.write("usage: icon-generator double|single <output directory>\n".data(using: .utf8)!)
    exit(2)
}
let directory = URL(fileURLWithPath: arguments[2], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let layers = composition(layout)
try writeSVG(layers, to: directory.appendingPathComponent("AppIcon-\(layout.rawValue).svg"))
try writePNG(render(layers, pixels: 1024), to: directory.appendingPathComponent("AppIcon-\(layout.rawValue)-1024.png"))
let small = render(layers, pixels: 60)
try writePNG(small, to: directory.appendingPathComponent("AppIcon-\(layout.rawValue)-60.png"))
try writePNG(enlarge(small, by: 6), to: directory.appendingPathComponent("AppIcon-\(layout.rawValue)-60-zoom.png"))
print("wrote \(layout.rawValue) to \(directory.path)")
