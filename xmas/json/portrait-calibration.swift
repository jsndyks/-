#!/usr/bin/env swift
// Portrait calibration v1.0 — local macOS Vision analysis, no JPEG output.
import Foundation
import CoreGraphics
import ImageIO
import Vision
import Darwin

struct PixelPoint: Codable {
    let x: Double
    let y: Double
}

struct Crop: Codable {
    let x: Int
    let y: Int
    let width: Int
    let height: Int
    var rect: CGRect {
        CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(width), height: CGFloat(height))
    }
}

struct Eyes: Codable {
    // Coordinates are relative to the top-left corner of this frame's crop.
    let left: PixelPoint
    let right: PixelPoint
    let midpoint: PixelPoint
    let distance: Double
    let angleDegrees: Double
    let confidence: Double
}

struct Frame: Codable {
    let month: Int
    let crop: Crop
    let eyes: Eyes?
    let status: String
}

struct YearGrid: Codable {
    let year: Int
    let image: String
    let width: Int
    let height: Int
    let layout: String
    let frames: [Frame]
}

struct Alignment: Codable {
    let schemaVersion: Int
    let columns: Int
    let rows: Int
    let coordinateSystem: String
    let pages: [String: [YearGrid]]
}

struct GridSource {
    let person: String
    let year: Int
    let path: String
}

func usage() {
    print("""
    Usage: swift portrait-calibration.swift [--dry-run] [--person NAME] [--year YYYY] [--output FILE]

    Run from the Xmas folder containing your year and person directories.
    Default pages: alma, nell, brook, fred.
    Default output: portrait-alignment.json (or a person/year-specific file for a test).
    Original JPEGs and Markdown files are never modified.
    """)
}

var people = ["alma", "nell", "brook", "fred"]
var yearFilter: Int? = nil
var dryRun = false
var outputArgument: String? = nil

let args = Array(CommandLine.arguments.dropFirst())
var argIndex = 0
while argIndex < args.count {
    let arg = args[argIndex]
    switch arg {
    case "--help", "-h":
        usage()
        exit(0)
    case "--dry-run":
        dryRun = true
    case "--person", "--year", "--output":
        guard argIndex + 1 < args.count else {
            print("Missing value for \(arg)")
            usage()
            exit(2)
        }
        argIndex += 1
        let value = args[argIndex]
        if arg == "--person" {
            // Only normal relative directory names are accepted.
            guard !value.isEmpty, value.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil else {
                print("Invalid person directory: \(value)")
                exit(2)
            }
            people = [value]
        } else if arg == "--year" {
            guard let year = Int(value), (2000...2099).contains(year) else {
                print("Invalid year: \(value)")
                exit(2)
            }
            yearFilter = year
        } else {
            outputArgument = value
        }
    default:
        print("Unknown argument: \(arg)")
        usage()
        exit(2)
    }
    argIndex += 1
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
let fm = FileManager.default
let commentPattern = try! NSRegularExpression(pattern: "<!--[\\s\\S]*?-->")
let hrefPattern = try! NSRegularExpression(
    pattern: #"href\s*=\s*["'](\.\./(20\d{2})/[^"'<>]+-3600x2400\.jpg)["']"#,
    options: [.caseInsensitive]
)

func gridSources(person: String) -> [GridSource] {
    let index = root.appendingPathComponent(person).appendingPathComponent("index.md")
    guard let markdown = try? String(contentsOf: index, encoding: .utf8) else {
        print("Page not found or unreadable: \(person)/index.md")
        return []
    }
    let clean = commentPattern.stringByReplacingMatches(
        in: markdown, range: NSRange(markdown.startIndex..., in: markdown), withTemplate: ""
    )
    var seen = Set<String>()
    var sources = [GridSource]()
    for match in hrefPattern.matches(in: clean, range: NSRange(clean.startIndex..., in: clean)) {
        guard let pathRange = Range(match.range(at: 1), in: clean),
              let yearRange = Range(match.range(at: 2), in: clean),
              let year = Int(clean[yearRange]) else { continue }
        if let filter = yearFilter, year != filter { continue }
        let href = String(clean[pathRange])
        let relative = String(href.dropFirst(3))
        let decoded = relative.removingPercentEncoding ?? relative
        // Only files within the selected year directory are accepted.
        guard !decoded.split(separator: "/").contains(".."),
              seen.insert(decoded).inserted else { continue }
        sources.append(GridSource(person: person, year: year, path: decoded))
    }
    return sources.sorted { a, b in a.year == b.year ? a.path < b.path : a.year < b.year }
}

func loadImage(_ url: URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    // Decode at original dimensions and honour EXIF orientation in memory.
    let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
    let w = props?[kCGImagePropertyPixelWidth as String] as? Int ?? 3600
    let h = props?[kCGImagePropertyPixelHeight as String] as? Int ?? 2400
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: max(w, h),
        kCGImageSourceShouldCacheImmediately: true
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
}

// The 4x3 square portrait area normally occupies the left 8/9 of a
// 3600x2400 postcard. Look for three regularly spaced white vertical
// gutters to refine that estimate, including grids without a title strip.
struct WhiteRun {
    let center: Double
    let score: Double
}

func whiteColumnRuns(_ image: CGImage) -> (runs: [WhiteRun], width: Int, height: Int)? {
    let w = 450
    let h = max(1, Int((Double(image.height) / Double(image.width) * Double(w)).rounded()))
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    let drew = pixels.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) -> Bool in
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(
            data: buffer.baseAddress, width: w, height: h,
            bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmapInfo
        ) else { return false }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        return true
    }
    guard drew else { return nil }

    let top = Int(Double(h) * 0.06)
    let bottom = max(top + 1, Int(Double(h) * 0.94))
    var scores = [Double](repeating: 0, count: w)
    for x in 0..<w {
        var white = 0
        for y in top..<bottom {
            let i = (y * w + x) * 4
            if pixels[i] >= 237 && pixels[i + 1] >= 237 && pixels[i + 2] >= 237 {
                white += 1
            }
        }
        scores[x] = Double(white) / Double(bottom - top)
    }

    var runs = [WhiteRun]()
    var x = 0
    while x < w {
        if scores[x] < 0.86 {
            x += 1
            continue
        }
        let start = x
        var total = 0.0
        while x < w && scores[x] >= 0.86 {
            total += scores[x]
            x += 1
        }
        let length = x - start
        // Exclude outer borders and wide white label strips.
        if start > 1 && x < w - 1 && length <= max(4, Int(Double(w) * 0.045)) {
            runs.append(WhiteRun(center: (Double(start) + Double(x - 1)) / 2.0, score: total / Double(length)))
        }
    }
    return (runs, w, h)
}

func columnBoundaries(_ image: CGImage) -> (bounds: [Double], layout: String) {
    let fallbackWidth = min(Double(image.width), Double(image.height) * 4.0 / 3.0)
    let fallback = (0...4).map { fallbackWidth * Double($0) / 4.0 }
    guard let sampled = whiteColumnRuns(image), sampled.runs.count >= 3 else {
        return (fallback, "assumed-square-grid")
    }
    let runs = sampled.runs
    let w = Double(sampled.width)
    let expectedPitch = min(w / 4.0, Double(sampled.height) / 3.0)

    var bestScore = Double.infinity
    var best: [Double]?
    for i in 0..<(runs.count - 2) {
        for j in (i + 1)..<(runs.count - 1) {
            for k in (j + 1)..<runs.count {
                let a = runs[i], b = runs[j], c = runs[k]
                let d1 = b.center - a.center
                let d2 = c.center - b.center
                let pitch = (d1 + d2) / 2.0
                guard pitch >= expectedPitch * 0.82, pitch <= expectedPitch * 1.17,
                      abs(d1 - d2) <= pitch * 0.075 else { continue }
                let left = a.center - pitch
                let right = c.center + pitch
                guard left >= -0.035 * w, left <= 0.075 * w,
                      right >= 0.76 * w, right <= 1.035 * w else { continue }

                let score = 4.0 * abs(d1 - d2) / pitch
                    + 0.3 * abs(pitch - expectedPitch) / expectedPitch
                    + (3.0 - a.score - b.score - c.score)
                if score < bestScore {
                    bestScore = score
                    best = [max(0, left), a.center, b.center, c.center, min(w, right)]
                }
            }
        }
    }
    if let best = best {
        let ratio = Double(image.width) / w
        return (best.map { $0 * ratio }, "detected-white-gutters")
    }
    return (fallback, "assumed-square-grid")
}

func frameCrop(_ image: CGImage, _ columns: [Double], row: Int, column: Int) -> Crop {
    let x0 = columns[column]
    let x1 = columns[column + 1]
    let rowHeight = Double(image.height) / 3.0
    let y0 = Double(row) * rowHeight
    let y1 = Double(row + 1) * rowHeight
    // Remove narrow grid lines / adjacent tile edges before detection.
    let ix = max(2.0, (x1 - x0) * 0.015)
    let iy = max(2.0, (y1 - y0) * 0.015)
    let left = max(0, Int((x0 + ix).rounded()))
    let top = max(0, Int((y0 + iy).rounded()))
    let right = min(image.width, Int((x1 - ix).rounded()))
    let bottom = min(image.height, Int((y1 - iy).rounded()))
    return Crop(x: left, y: top, width: max(1, right - left), height: max(1, bottom - top))
}

func eyeCenter(_ region: VNFaceLandmarkRegion2D, face: VNFaceObservation, width: Int, height: Int) -> PixelPoint? {
    let points = region.normalizedPoints
    guard !points.isEmpty else { return nil }
    let count = CGFloat(points.count)
    let x = points.reduce(CGFloat(0)) { $0 + $1.x } / count
    let y = points.reduce(CGFloat(0)) { $0 + $1.y } / count
    // Vision: bottom-left origin; CSS: top-left origin.
    let px = face.boundingBox.minX + x * face.boundingBox.width
    let py = face.boundingBox.minY + y * face.boundingBox.height
    return PixelPoint(x: Double(px) * Double(width), y: (1.0 - Double(py)) * Double(height))
}

func findEyes(_ image: CGImage) throws -> Eyes? {
    let request = VNDetectFaceLandmarksRequest()
    let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
    try handler.perform([request])
    let faces = request.results ?? []
    // Choose the largest face with usable landmarks, not an identity.
    let ordered = faces.sorted {
        $0.boundingBox.width * $0.boundingBox.height > $1.boundingBox.width * $1.boundingBox.height
    }
    for face in ordered {
        guard let landmarks = face.landmarks else { continue }
        let leftRegion: VNFaceLandmarkRegion2D?
        let rightRegion: VNFaceLandmarkRegion2D?
        if let leftPupil = landmarks.leftPupil, let rightPupil = landmarks.rightPupil {
            leftRegion = leftPupil
            rightRegion = rightPupil
        } else {
            leftRegion = landmarks.leftEye
            rightRegion = landmarks.rightEye
        }
        guard let le = leftRegion, let re = rightRegion,
              let a = eyeCenter(le, face: face, width: image.width, height: image.height),
              let b = eyeCenter(re, face: face, width: image.width, height: image.height) else { continue }

        // Screen-left and screen-right, rather than anatomical names.
        let left = a.x <= b.x ? a : b
        let right = a.x <= b.x ? b : a
        let dx = right.x - left.x
        let dy = right.y - left.y
        let distance = hypot(dx, dy)
        let angle = atan2(dy, dx) * 180.0 / Double.pi
        let points = [left, right]
        guard points.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.x >= 0 && $0.y >= 0 &&
                                 $0.x <= Double(image.width) && $0.y <= Double(image.height) }),
              distance >= Double(image.width) * 0.045,
              distance <= Double(image.width) * 0.8,
              abs(angle) <= 45.0 else { continue }

        return Eyes(
            left: left, right: right,
            midpoint: PixelPoint(x: (left.x + right.x) / 2.0, y: (left.y + right.y) / 2.0),
            distance: distance, angleDegrees: angle, confidence: Double(face.confidence)
        )
    }
    return nil
}

let sources = people.flatMap { gridSources(person: $0) }
guard !sources.isEmpty else {
    print("No matching yearly grids found. Run this script from the Xmas folder.")
    exit(1)
}

print("Found \(sources.count) yearly grids across \(people.joined(separator: ", ")).")
if dryRun {
    for src in sources {
        let exists = fm.fileExists(atPath: root.appendingPathComponent(src.path).path)
        print("\(exists ? "OK" : "MISSING") \(src.person) \(src.year): \(src.path)")
    }
    exit(0)
}

var result = [String: [YearGrid]]()
var totalFrames = 0
var alignedFrames = 0
var missingGrids = 0
for source in sources {
    let url = root.appendingPathComponent(source.path)
    guard let image = loadImage(url) else {
        print("MISSING/UNREADABLE \(source.person) \(source.year): \(source.path)")
        missingGrids += 1
        continue
    }
    let geometry = columnBoundaries(image)
    var frames = [Frame]()
    var found = 0
    for month in 1...12 {
        let index = month - 1
        let crop = frameCrop(image, geometry.bounds, row: index / 4, column: index % 4)
        var eyes: Eyes? = nil
        var status = "no-usable-eye-pair"
        if let cell = image.cropping(to: crop.rect) {
            do {
                eyes = try findEyes(cell)
                if eyes != nil {
                    status = "aligned"
                    found += 1
                }
            } catch {
                status = "vision-error"
                print("VISION ERROR \(source.person) \(String(format:"%02d", month))/\(source.year): \(error.localizedDescription)")
            }
        } else {
            status = "invalid-crop"
        }
        frames.append(Frame(month: month, crop: crop, eyes: eyes, status: status))
        if eyes == nil {
            print("UNALIGNED \(source.person) \(String(format:"%02d", month))/\(source.year) (\(status))")
        }
    }
    totalFrames += 12
    alignedFrames += found
    result[source.person, default: []].append(
        YearGrid(year: source.year, image: source.path,
                 width: image.width, height: image.height,
                 layout: geometry.layout, frames: frames)
    )
    print("\(source.person) \(source.year): \(found)/12 eye pairs [\(geometry.layout)]")
}

guard totalFrames > 0 else {
    print("No grids could be read. No alignment data written.")
    exit(1)
}

let data = Alignment(
    schemaVersion: 1,
    columns: 4,
    rows: 3,
    coordinateSystem: "pixels, origin top-left; crop relative to full grid, eyes relative to crop",
    pages: result
)
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
var suffix = people.count == 1 ? "-" + people[0] : ""
if let year = yearFilter { suffix += "-\(year)" }
let output = outputArgument ?? "portrait-alignment\(suffix).json"
let outputURL = URL(fileURLWithPath: output, relativeTo: root).standardizedFileURL

// Refuse to overwrite photos, Markdown, or a non-JSON destination.
guard outputURL.pathExtension.lowercased() == "json" else {
    print("Output must be a JSON file.")
    exit(2)
}

do {
    let json = try encoder.encode(data)
    try json.write(to: outputURL, options: .atomic)
} catch {
    print("Failed to write alignment JSON: \(error.localizedDescription)")
    exit(1)
}

print("----------------------------------------------------")
print("Grid images analysed: \(totalFrames / 12)")
print("Grid images missing/unreadable: \(missingGrids)")
print("Portraits with usable eye pairs: \(alignedFrames)/\(totalFrames)")
print("Unaligned portraits: \(totalFrames - alignedFrames)")
print("Written: \(outputURL.path)")
print("Original JPEGs and Markdown files were not modified.")
