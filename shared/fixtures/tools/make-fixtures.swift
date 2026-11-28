#!/usr/bin/env swift
// Generates the synthetic equirectangular test panoramas in shared/fixtures/panoramas/.
// Run from the repo root:  swift shared/fixtures/tools/make-fixtures.swift
//
// Fixtures must be synthetic (CLAUDE.md), so every pixel here is drawn from code.
// The layout follows shared/spec/projection.md §1: longitude λ runs left → right over
// [−180°, 180°), latitude φ runs top → bottom from +90° to −90°, and λ = 0° is the image centre.
//
// Output is deterministic for a given macOS version. Font rasterisation can differ between
// macOS releases, so regenerated files may not be byte-identical to the committed ones.

import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let outputDirectory = URL(fileURLWithPath: "shared/fixtures/panoramas", isDirectory: true)

// Marker colours. Each one is far from the others and from the grey grid, so a golden
// render or a quick look tells at once which direction the view is facing.
struct RGB { let r, g, b: CGFloat }
let background = RGB(r: 0.16, g: 0.16, b: 0.18)
let minorLine = RGB(r: 0.34, g: 0.34, b: 0.38)
let majorLine = RGB(r: 0.72, g: 0.72, b: 0.76)
let equatorLine = RGB(r: 1.00, g: 1.00, b: 1.00)
let labelColour = RGB(r: 0.92, g: 0.92, b: 0.92)

struct Marker { let name: String; let longitude: Double; let colour: RGB }
let equatorMarkers = [
    Marker(name: "0°", longitude: 0, colour: RGB(r: 0.90, g: 0.10, b: 0.10)),      // red: yaw 0
    Marker(name: "90°", longitude: 90, colour: RGB(r: 0.10, g: 0.75, b: 0.20)),    // green: yaw 90
    Marker(name: "180°", longitude: 180, colour: RGB(r: 0.15, g: 0.35, b: 0.95)),  // blue: yaw 180 (the seam)
    Marker(name: "270°", longitude: -90, colour: RGB(r: 0.95, g: 0.80, b: 0.10)),  // yellow: yaw 270
]
let zenithColour = RGB(r: 0.85, g: 0.15, b: 0.85)  // magenta cap above φ = +80°
let nadirColour = RGB(r: 0.10, g: 0.80, b: 0.85)   // cyan cap below φ = −80°
let poleCapLatitude = 80.0
let markerRadiusDegrees = 10.0

func setFill(_ c: CGContext, _ rgb: RGB) { c.setFillColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1) }
func setStroke(_ c: CGContext, _ rgb: RGB) { c.setStrokeColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1) }

/// Draws a full 2:1 panorama of the given width.
func makePanorama(width: Int) -> CGImage {
    let height = width / 2
    let w = CGFloat(width), h = CGFloat(height)
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    // CoreGraphics has a bottom-left origin, so y = (0.5 + φ/180)·H puts φ = +90° on the top row.
    func x(_ longitude: Double) -> CGFloat { CGFloat(0.5 + longitude / 360) * w }
    func y(_ latitude: Double) -> CGFloat { CGFloat(0.5 + latitude / 180) * h }
    let degree = w / 360
    let scale = w / 2048

    setFill(context, background)
    context.fill(CGRect(x: 0, y: 0, width: w, height: h))

    setFill(context, zenithColour)
    context.fill(CGRect(x: 0, y: y(poleCapLatitude), width: w, height: h - y(poleCapLatitude)))
    setFill(context, nadirColour)
    context.fill(CGRect(x: 0, y: 0, width: w, height: y(-poleCapLatitude)))

    // The 180° marker straddles the seam, so draw it at both edges; each half is clipped by the image.
    for marker in equatorMarkers {
        setFill(context, marker.colour)
        for cx in marker.longitude == 180 ? [x(-180), x(180)] : [x(marker.longitude)] {
            let r = markerRadiusDegrees * degree
            context.fillEllipse(in: CGRect(x: cx - r, y: y(0) - r, width: 2 * r, height: 2 * r))
        }
    }

    // Grid: minor lines every 10°, major every 30°, the equator brightest.
    for step in stride(from: -180, through: 180, by: 10) {
        let major = step % 30 == 0
        setStroke(context, major ? majorLine : minorLine)
        context.setLineWidth((major ? 2 : 1) * scale)
        context.strokeLineSegments(between: [CGPoint(x: x(Double(step)), y: 0), CGPoint(x: x(Double(step)), y: h)])
    }
    for step in stride(from: -90, through: 90, by: 10) {
        let major = step % 30 == 0
        setStroke(context, step == 0 ? equatorLine : (major ? majorLine : minorLine))
        context.setLineWidth((step == 0 ? 3 : (major ? 2 : 1)) * scale)
        context.strokeLineSegments(between: [CGPoint(x: 0, y: y(Double(step))), CGPoint(x: w, y: y(Double(step)))])
    }

    // Labels make orientation unambiguous: mirrored or upside-down text shows a projection bug.
    let small = CTFontCreateWithName("Menlo-Bold" as CFString, 14 * scale, nil)
    let large = CTFontCreateWithName("Menlo-Bold" as CFString, 28 * scale, nil)
    func draw(_ text: String, font: CTFont, colour: RGB, centreX: CGFloat, centreY: CGFloat) {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                CGColor(srgbRed: colour.r, green: colour.g, blue: colour.b, alpha: 1),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        context.textPosition = CGPoint(x: centreX - bounds.midX, y: centreY - bounds.midY)
        CTLineDraw(line, context)
    }
    // Anything on the ±180° meridian is drawn centred on both edges, so each edge holds half of it.
    // The text reads whole only when the renderer wraps the seam correctly (US-02 "Yaw wraps around").
    func centres(_ longitude: Double) -> [CGFloat] { longitude == 180 || longitude == -180 ? [0, w] : [x(longitude)] }
    for longitude in stride(from: -180, to: 180, by: 30) {
        for latitude in stride(from: -60, through: 60, by: 30) where !(latitude == 0 && longitude % 90 == 0) {
            let lon = longitude == -180 ? "±180" : String(format: "%+d", longitude)
            for cx in centres(Double(longitude)) {
                draw("λ\(lon) φ\(String(format: "%+d", latitude))", font: small, colour: labelColour,
                     centreX: cx, centreY: y(Double(latitude)) + 12 * scale)
            }
        }
    }
    for marker in equatorMarkers {
        for cx in centres(marker.longitude) {
            draw("yaw \(marker.name)", font: large, colour: marker.colour,
                 centreX: cx, centreY: y(-markerRadiusDegrees - 4))
        }
    }
    let black = RGB(r: 0, g: 0, b: 0)
    for longitude in stride(from: -180, to: 180, by: 90) {
        draw("ZENITH", font: large, colour: black, centreX: x(Double(longitude) + 45), centreY: y(85))
        draw("NADIR", font: large, colour: black, centreX: x(Double(longitude) + 45), centreY: y(-85))
    }
    return context.makeImage()!
}

/// XMP GPano fields to embed, in file order. Only what a fixture lists is written, so a fixture
/// can leave out ProjectionType or the crop fields on purpose (detection.md §2–§3).
typealias GPanoFields = [(String, String)]

/// GPano for a full, uncropped panorama with the given headings (camera.md §3).
func fullGPano(width: Int, height: Int, poseHeading: Double, initialViewHeading: Double) -> GPanoFields {
    [
        ("UsePanoramaViewer", "True"),
        ("ProjectionType", "equirectangular"),
        ("FullPanoWidthPixels", "\(width)"),
        ("FullPanoHeightPixels", "\(height)"),
        ("CroppedAreaImageWidthPixels", "\(width)"),
        ("CroppedAreaImageHeightPixels", "\(height)"),
        ("CroppedAreaLeftPixels", "0"),
        ("CroppedAreaTopPixels", "0"),
        ("PoseHeadingDegrees", String(poseHeading)),
        ("InitialViewHeadingDegrees", String(initialViewHeading)),
    ]
}

/// GPano for a partial panorama cut out of a full one (detection.md §3).
func cropGPano(fullWidth: Int, fullHeight: Int, crop: CGRect) -> GPanoFields {
    [
        ("UsePanoramaViewer", "True"),
        ("ProjectionType", "equirectangular"),
        ("FullPanoWidthPixels", "\(fullWidth)"),
        ("FullPanoHeightPixels", "\(fullHeight)"),
        ("CroppedAreaImageWidthPixels", "\(Int(crop.width))"),
        ("CroppedAreaImageHeightPixels", "\(Int(crop.height))"),
        ("CroppedAreaLeftPixels", "\(Int(crop.minX))"),
        ("CroppedAreaTopPixels", "\(Int(crop.minY))"),
    ]
}

/// Synthetic EXIF for the info panel (US-11). The camera is fictional on purpose.
struct EXIF { let captureDate: String; let model: String }
let fixtureEXIF = EXIF(captureDate: "2026:11:29 10:30:00", model: "Sphaera Synthetic Camera")

func write(_ image: CGImage, to name: String, type: UTType, gpano: GPanoFields? = nil,
           exif: EXIF? = nil, orientation: CGImagePropertyOrientation = .up) throws {
    let url = outputDirectory.appendingPathComponent(name)
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    var properties: [CFString: Any] = [:]
    if type == .jpeg { properties[kCGImageDestinationLossyCompressionQuality] = 0.9 }
    if orientation != .up { properties[kCGImagePropertyOrientation] = orientation.rawValue }
    if let exif {
        properties[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifDateTimeOriginal: exif.captureDate]
        properties[kCGImagePropertyTIFFDictionary] = [
            kCGImagePropertyTIFFMake: "Sphaera", kCGImagePropertyTIFFModel: exif.model,
        ]
    }

    if let gpano {
        let metadata = CGImageMetadataCreateMutable()
        let namespace = "http://ns.google.com/photos/1.0/panorama/" as CFString
        guard CGImageMetadataRegisterNamespaceForPrefix(metadata, namespace, "GPano" as CFString, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for (key, value) in gpano {
            guard CGImageMetadataSetValueWithPath(metadata, nil, "GPano:\(key)" as CFString, value as CFString) else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
        CGImageDestinationAddImageAndMetadata(destination, image, metadata, properties as CFDictionary)
    } else {
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    }
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    print("wrote \(url.path)")
}

/// Redraws an image at another size, stretching it (used for non-2:1 and boundary fixtures).
func resized(_ image: CGImage, width: Int, height: Int) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

/// A flat (non-panorama) photo: a distinct colour in each corner and an upright "TOP" label, so a
/// rotated, mirrored or stretched display is obvious (US-06 "Ordinary photo", detection.md §5).
let flatCorners = (topLeft: RGB(r: 0.90, g: 0.10, b: 0.10), topRight: RGB(r: 0.10, g: 0.75, b: 0.20),
                   bottomLeft: RGB(r: 0.15, g: 0.35, b: 0.95), bottomRight: RGB(r: 0.95, g: 0.80, b: 0.10))
func makeFlatPhoto(width: Int, height: Int) -> CGImage {
    let w = CGFloat(width), h = CGFloat(height)
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    setFill(context, RGB(r: 0.55, g: 0.55, b: 0.58))
    context.fill(CGRect(x: 0, y: 0, width: w, height: h))
    // Corner squares, a quarter of the shorter side. CoreGraphics' origin is bottom-left.
    let side = min(w, h) / 4
    setFill(context, flatCorners.topLeft); context.fill(CGRect(x: 0, y: h - side, width: side, height: side))
    setFill(context, flatCorners.topRight); context.fill(CGRect(x: w - side, y: h - side, width: side, height: side))
    setFill(context, flatCorners.bottomLeft); context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    setFill(context, flatCorners.bottomRight); context.fill(CGRect(x: w - side, y: 0, width: side, height: side))
    let font = CTFontCreateWithName("Menlo-Bold" as CFString, side / 2, nil)
    let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): font,
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1),
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: "TOP", attributes: attributes))
    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    context.textPosition = CGPoint(x: w / 2 - bounds.midX, y: h - side / 2 - bounds.midY)
    CTLineDraw(line, context)
    return context.makeImage()!
}

/// Stores `image` turned 90° anticlockwise, so EXIF orientation 6 (turn 90° clockwise to display)
/// shows it upright again at its original size.
func storedForOrientation6(_ image: CGImage) -> CGImage {
    let context = CGContext(
        data: nil, width: image.height, height: image.width, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    // (x, y) → (height − y, x): an anticlockwise quarter turn in CoreGraphics' y-up space.
    context.translateBy(x: CGFloat(image.height), y: 0)
    context.rotate(by: .pi / 2)
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return context.makeImage()!
}

try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
let small = makePanorama(width: 2048)
try write(small, to: "grid-2048x1024.png", type: .png)
try write(makePanorama(width: 8192), to: "grid-8192x4096.png", type: .png)
// Pose 30°, initial view 120° → default yaw 90° (camera.md §9 "Default view with heading"),
// so the green "yaw 90°" marker is centred when this file opens.
try write(small, to: "gpano-heading-2048x1024.jpg", type: .jpeg,
          gpano: fullGPano(width: 2048, height: 1024, poseHeading: 30, initialViewHeading: 120))

// phase-02 (US-06, US-07, US-11). Crop rectangles use the image's top-left origin, as GPano does.
// Crop P of detection.md §7: 240° × 100° cut from a 3600 × 1800 panorama, left 400, top 300.
let partialCrop = CGRect(x: 400, y: 300, width: 2400, height: 1000)
try write(makePanorama(width: 3600).cropping(to: partialCrop)!, to: "partial-2400x1000.jpg", type: .jpeg,
          gpano: cropGPano(fullWidth: 3600, fullHeight: 1800, crop: partialCrop), exif: fixtureEXIF)
// Crop B: the full 360° but only φ ∈ [−45°, 45°], like a phone's panorama mode.
let bandCrop = CGRect(x: 0, y: 512, width: 4096, height: 1024)
try write(makePanorama(width: 4096).cropping(to: bandCrop)!, to: "band-4096x1024.jpg", type: .jpeg,
          gpano: cropGPano(fullWidth: 4096, fullHeight: 2048, crop: bandCrop))
// Marked equirectangular but 3:1 and without crop fields: a full panorama, stretched (detection.md §2 rule 1).
try write(resized(small, width: 3000, height: 1000), to: "gpano-equirect-3000x1000.jpg", type: .jpeg,
          gpano: [("ProjectionType", "equirectangular")])
// Either side of the 2:1 ± 1% boundary, without XMP (detection.md §2 rule 3).
try write(resized(small, width: 2020, height: 1000), to: "aspect-2020x1000.png", type: .png)
try write(resized(small, width: 2021, height: 1000), to: "aspect-2021x1000.png", type: .png)
// Flat photos: one plain, one stored sideways with EXIF orientation 6 that must display identically.
let flat = makeFlatPhoto(width: 1600, height: 1200)
try write(flat, to: "flat-1600x1200.png", type: .png, exif: nil)
try write(storedForOrientation6(flat), to: "flat-orientation6-1600x1200.jpg", type: .jpeg,
          exif: fixtureEXIF, orientation: .right)
