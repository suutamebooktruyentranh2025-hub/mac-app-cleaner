#!/usr/bin/env swift
import Cocoa
import CoreGraphics

/// Creates an Apple macOS HIG-compliant continuous squircle path inside `rect`.
func makeSquirclePath(in rect: CGRect, cornerRadius: CGFloat) -> CGPath {
    let bezier = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
    let cgPath = CGMutablePath()
    var points = [NSPoint](repeating: .zero, count: 3)
    for i in 0..<bezier.elementCount {
        let type = bezier.element(at: i, associatedPoints: &points)
        switch type {
        case .moveTo:
            cgPath.move(to: points[0])
        case .lineTo:
            cgPath.addLine(to: points[0])
        case .curveTo, .cubicCurveTo:
            cgPath.addCurve(to: points[2], control1: points[0], control2: points[1])
        case .quadraticCurveTo:
            cgPath.addQuadCurve(to: points[1], control: points[0])
        case .closePath:
            cgPath.closeSubpath()
        @unknown default:
            break
        }
    }
    return cgPath
}

func renderMasterIcon(from masterArtworkURL: URL?) -> CGImage? {
    let width = 1024
    let height = 1024
    let colorSpace = CGColorSpaceCreateDeviceRGB()

    guard let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        return nil
    }

    context.interpolationQuality = .high
    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)
    context.clear(CGRect(x: 0, y: 0, width: width, height: height))

    // Standard macOS Big Sur / Sonoma / Sequoia icon grid: 824x824 centered in 1024x1024
    let squircleRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let cornerRadius: CGFloat = 185.4
    let squirclePath = makeSquirclePath(in: squircleRect, cornerRadius: cornerRadius)

    // 1. Clean neutral macOS Dock drop shadow behind pure white tile
    context.saveGState()
    context.setShadow(
        offset: CGSize(width: 0, height: -14),
        blur: 28,
        color: CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.22)
    )
    context.addPath(squirclePath)
    context.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0))
    context.fillPath()
    context.restoreGState()

    // 2. Clip to squircle and draw minimalist white-tile artwork
    context.saveGState()
    context.addPath(squirclePath)
    context.clip()

    // Pure bright white tile base
    context.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0))
    context.fill(squircleRect)

    if let artworkURL = masterArtworkURL,
       let nsImage = NSImage(contentsOf: artworkURL),
       let cgArtwork = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) {
        // Gently enlarge centered emblem so visual weight matches native macOS white-tile Dock icons
        let drawRect = squircleRect.insetBy(dx: -64, dy: -64)
        context.draw(cgArtwork, in: drawRect)
    }

    // 3. Whisper-subtle hairline rim so the pure white squircle reads crisply on both Light and Dark surfaces
    context.setStrokeColor(CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.07))
    context.setLineWidth(3.0)
    context.addPath(squirclePath)
    context.strokePath()

    context.restoreGState()

    return context.makeImage()
}

func writePNG(from cgImage: CGImage, pixelSize: Int, to url: URL) throws {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let context = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        throw NSError(domain: "IconGen", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create CGContext"])
    }

    context.interpolationQuality = .high
    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: pixelSize, height: pixelSize))

    guard let scaled = context.makeImage() else {
        throw NSError(domain: "IconGen", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to make scaled image"])
    }

    let rep = NSBitmapImageRep(cgImage: scaled)
    rep.size = NSSize(width: pixelSize, height: pixelSize)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
    }
    try data.write(to: url, options: .atomic)
}

let fileManager = FileManager.default
let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let rootURL = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let resourcesURL = rootURL.appendingPathComponent("Sources/MacAppCleaner/Resources")
let masterArtworkURL = resourcesURL.appendingPathComponent("AppIcon-Master.png")
let iconsetURL = rootURL.appendingPathComponent("build/MacAppCleaner.iconset")
let icnsOutputURL = resourcesURL.appendingPathComponent("AppIcon.icns")
let appIconPngURL = resourcesURL.appendingPathComponent("AppIcon.png")

try fileManager.createDirectory(at: resourcesURL, withIntermediateDirectories: true)
try? fileManager.removeItem(at: iconsetURL)
try fileManager.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let artworkSource: URL? = fileManager.fileExists(atPath: masterArtworkURL.path) ? masterArtworkURL : nil
guard let masterCGImage = renderMasterIcon(from: artworkSource) else {
    fputs("Failed to render master icon\n", stderr)
    exit(1)
}

let iconSizes: [(name: String, pixelSize: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for item in iconSizes {
    let destURL = iconsetURL.appendingPathComponent(item.name)
    try writePNG(from: masterCGImage, pixelSize: item.pixelSize, to: destURL)
}

// Write 512x512 PNG for in-app branding (Sidebar Header / About)
try writePNG(from: masterCGImage, pixelSize: 512, to: appIconPngURL)

print("Running iconutil to generate AppIcon.icns...")
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconsetURL.path, "-o", icnsOutputURL.path]
try process.run()
process.waitUntilExit()

if process.terminationStatus == 0 {
    try? fileManager.removeItem(at: iconsetURL)
    print("Successfully generated AppIcon.icns at: \(icnsOutputURL.path)")
    print("Successfully generated AppIcon.png at: \(appIconPngURL.path)")
} else {
    fputs("iconutil failed with code: \(process.terminationStatus)\n", stderr)
    exit(1)
}
