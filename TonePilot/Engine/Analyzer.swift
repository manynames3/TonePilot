// TonePilotAnalyzer — local, read-only measurements of a Lightroom-rendered JPEG preview.
//
//   TonePilotAnalyzer <preview.jpg> [--original <source file>]
//   TonePilotAnalyzer --selftest
//
// Measures what a photographer looks at first: faces. Everything runs on-device
// (Vision + CoreGraphics); nothing leaves the Mac. These are approximations made on an
// 8-bit sRGB preview, NOT colorimetric measurements of the RAW file. The original is
// only opened for EXIF metadata; its pixels are never decoded.
import Foundation
import CoreGraphics
import ImageIO
import Vision

struct Lab { var L: Double; var a: Double; var b: Double }

@inline(__always) func toLinear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
@inline(__always) func toSRGB(_ c: Double) -> Double { c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055 }

func labFromLinear(_ r: Double, _ g: Double, _ b: Double) -> Lab {
    let x = (0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047
    let y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b
    let z = (0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883
    func f(_ t: Double) -> Double { t > 216.0 / 24389.0 ? cbrt(t) : (24389.0 / 27.0 * t + 16) / 116 }
    return Lab(L: 116 * f(y) - 16, a: 500 * (f(x) - f(y)), b: 200 * (f(y) - f(z)))
}

func round4(_ x: Double) -> Double { (x * 10000).rounded() / 10000 }

struct Pixels {
    let width: Int, height: Int
    var data: [UInt8]
    init(_ image: CGImage, maxEdge: Int = 512) throws {
        let scale = min(1.0, Double(maxEdge) / Double(max(image.width, image.height)))
        width = max(1, Int(Double(image.width) * scale)); height = max(1, Int(Double(image.height) * scale))
        data = [UInt8](repeating: 0, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw NSError(domain: "TonePilot", code: 2, userInfo: [NSLocalizedDescriptionKey: "Cannot create bitmap"])
        }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    @inline(__always) func rgb(_ x: Int, _ y: Int) -> (Double, Double, Double) {
        let i = (y * width + x) * 4
        return (Double(data[i]) / 255, Double(data[i + 1]) / 255, Double(data[i + 2]) / 255)
    }
}

func quantile(_ sorted: [Double], _ p: Double) -> Double {
    sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * p))]
}
func median(_ values: [Double]) -> Double {
    guard !values.isEmpty else { return 0 }
    let v = values.sorted()
    return (v[(v.count - 1) / 2] + v[v.count / 2]) / 2
}
// A stop either side of the middle must carry equal weight.
func subjectLuma(_ readings: [Double]) -> Double {
    let v = readings.sorted()
    guard !v.isEmpty else { return 0 }
    return sqrt(v[(v.count - 1) / 2] * v[v.count / 2])
}

let channelClip = 254.0 / 255.0
let clipLinear = toLinear(channelClip)

func globalStats(_ px: Pixels) -> [String: Any] {
    var lumas = [Double](); lumas.reserveCapacity(px.width * px.height)
    var white = 0, channel = 0, shadow = 0, neutralCount = 0
    var neutralA = 0.0, neutralB = 0.0, meanLinear = 0.0
    // Bright, nearly colourless surfaces (white clothing, trim, overcast sky): a stricter
    // white-balance reference than all low-chroma pixels, which include beige and grey-brown.
    var whiteA = 0.0, whiteB = 0.0, whiteCount = 0
    var headroom = [Int](repeating: 0, count: 20)   // pixels that clip within k*0.05 EV
    var grid = [Double](repeating: 0, count: 16 * 3), gridN = [Int](repeating: 0, count: 16)
    for y in 0..<px.height {
        for x in 0..<px.width {
            let (r, g, b) = px.rgb(x, y)
            let lr = toLinear(r), lg = toLinear(g), lb = toLinear(b)
            let Y = 0.2126 * lr + 0.7152 * lg + 0.0722 * lb
            meanLinear += Y
            let ls = toSRGB(Y)
            lumas.append(ls)
            if r > 0.985 && g > 0.985 && b > 0.985 { white += 1 }
            let mx = max(lr, lg, lb)
            if max(r, g, b) >= channelClip { channel += 1 }
            else if mx > 0 {
                let room = log2(clipLinear / mx)
                if room <= 1.0 { let k = max(0, Int((room / 0.05).rounded(.up)) - 1); for j in k..<20 { headroom[j] += 1 } }
            }
            if ls < 0.025 { shadow += 1 }
            let c = (y * 4 / px.height) * 4 + (x * 4 / px.width)
            grid[c * 3] += lr; grid[c * 3 + 1] += lg; grid[c * 3 + 2] += lb; gridN[c] += 1
            if ls > 0.3 && ls < 0.95 {
                let lab = labFromLinear(lr, lg, lb)
                let chroma = hypot(lab.a, lab.b)
                if chroma < 8 { neutralA += lab.a; neutralB += lab.b; neutralCount += 1 }
                if chroma < 6 && ls > 0.6 && ls < 0.97 { whiteA += lab.a; whiteB += lab.b; whiteCount += 1 }
            }
        }
    }
    let total = Double(lumas.count)
    lumas.sort()
    var gridLab = [Double]()
    for c in 0..<16 {
        let n = Double(max(1, gridN[c]))
        let lab = labFromLinear(grid[c * 3] / n, grid[c * 3 + 1] / n, grid[c * 3 + 2] / n)
        gridLab += [round4(lab.L), round4(lab.a), round4(lab.b)]
    }
    let channelFraction = Double(channel) / total
    return [
        "luma": ["median": round4(quantile(lumas, 0.5)), "p05": round4(quantile(lumas, 0.05)),
                 "p95": round4(quantile(lumas, 0.95)), "meanLinear": round4(meanLinear / total)],
        "clip": ["white": round4(Double(white) / total), "channel": round4(channelFraction),
                 "deepShadow": round4(Double(shadow) / total)],
        "clipAtEV": headroom.map { round4(channelFraction + Double($0) / total) },
        "neutral": ["a": round4(neutralCount > 0 ? neutralA / Double(neutralCount) : 0),
                    "b": round4(neutralCount > 0 ? neutralB / Double(neutralCount) : 0),
                    "fraction": round4(Double(neutralCount) / total)],
        "whites": ["a": round4(whiteCount > 0 ? whiteA / Double(whiteCount) : 0),
                   "b": round4(whiteCount > 0 ? whiteB / Double(whiteCount) : 0),
                   "fraction": round4(Double(whiteCount) / total)],
        "grid": gridLab
    ]
}

// Face boxes use two cheek patches to reduce contamination from eyes, mouth and beard.
// No complexion or hue cut-off. If either side lacks samples, retain the broad reading.
func regionStats(_ px: Pixels, _ box: CGRect, cheeks: Bool = true) -> [String: Any]? {
    if cheeks {
        let left = CGRect(x: box.minX + box.width * 0.18, y: box.minY + box.height * 0.46,
                          width: box.width * 0.20, height: box.height * 0.16)
        let right = left.offsetBy(dx: box.width * 0.44, dy: 0)
        if let sample = sampleStats(px, [left, right]) { return sample }
    }
    let fallback = CGRect(x: box.minX + box.width * 0.25, y: box.minY + box.height * 0.40,
                          width: box.width * 0.5, height: box.height * 0.45)
    return sampleStats(px, [fallback])
}

func sampleStats(_ px: Pixels, _ regions: [CGRect]) -> [String: Any]? {
    var patches: [(r: Double, g: Double, b: Double, luma: Double)] = []
    var samples = 0
    for region in regions {
        var rs = [Double](), gs = [Double](), bs = [Double](), ys = [Double]()
        let rect = region.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !rect.isEmpty else { return nil }
        let xs = Int(Double(px.width) * rect.minX)..<Int(Double(px.width) * rect.maxX)
        let rows = Int(Double(px.height) * rect.minY)..<Int(Double(px.height) * rect.maxY)
        for y in rows { for x in xs {
            let (r, g, b) = px.rgb(x, y)
            let lr = toLinear(r), lg = toLinear(g), lb = toLinear(b)
            let Y = 0.2126 * lr + 0.7152 * lg + 0.0722 * lb
            let ls = toSRGB(Y)
            if ls < 0.05 || ls > 0.97 || max(r, g, b) >= channelClip { continue }
            rs.append(lr); gs.append(lg); bs.append(lb); ys.append(Y)
        } }
        guard ys.count >= 12 else { return nil }
        samples += ys.count
        patches.append((median(rs), median(gs), median(bs), median(ys)))
    }
    let lab = labFromLinear(median(patches.map(\.r)), median(patches.map(\.g)), median(patches.map(\.b)))
    var hue = atan2(lab.b, lab.a) * 180 / .pi
    if hue < 0 { hue += 360 }
    let luma = subjectLuma(patches.map(\.luma))
    return ["luma": round4(luma), "lumaSRGB": round4(toSRGB(luma)), "lab": [round4(lab.L), round4(lab.a), round4(lab.b)],
            "hue": round4(hue), "chroma": round4(hypot(lab.a, lab.b)), "samples": samples,
            "sampling": regions.count == 2 ? "cheeks" : "region"]
}

func topLeft(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height) }

// Union of full-person rectangles; retaining clothing and any background inside the
// rectangles is conservative. An uncovered face makes the engine use the whole frame.
func peopleHighlights(_ px: Pixels, people: [CGRect], faces: [CGRect]) -> [String: Any]? {
    let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
    guard !people.isEmpty, !faces.isEmpty,
          people.allSatisfy({ !$0.isEmpty && unit.contains($0) }),
          faces.allSatisfy({ face in people.contains { $0.contains(face) } }) else { return nil }
    var count = 0, clipped = 0
    var roomCounts = [Int](repeating: 0, count: 20)
    for y in 0..<px.height { for x in 0..<px.width {
        let point = CGPoint(x: (Double(x) + 0.5) / Double(px.width), y: (Double(y) + 0.5) / Double(px.height))
        guard people.contains(where: { $0.contains(point) }) else { continue }
        count += 1
        let (r, g, b) = px.rgb(x, y)
        if max(r, g, b) >= channelClip { clipped += 1; continue }
        let mx = max(toLinear(r), toLinear(g), toLinear(b))
        if mx > 0 {
            let room = log2(clipLinear / mx)
            if room <= 1 {
                let k = max(0, Int((room / 0.05).rounded(.up)) - 1)
                for j in k..<20 { roomCounts[j] += 1 }
            }
        }
    } }
    guard count > 0 else { return nil }
    return ["method": "people", "fraction": round4(Double(count) / Double(px.width * px.height)),
            "clip": ["channel": round4(Double(clipped) / Double(count))],
            "clipAtEV": roomCounts.map { round4(Double(clipped + $0) / Double(count)) }]
}

func subjectStats(_ image: CGImage, _ px: Pixels) -> [String: Any] {
    let faceRequest = VNDetectFaceRectanglesRequest()
    let humanRequest = VNDetectHumanRectanglesRequest()
    humanRequest.upperBodyOnly = false
    let handler = VNImageRequestHandler(cgImage: image, options: [:])
    try? handler.perform([faceRequest, humanRequest])
    var faces = [[String: Any]]()
    for f in (faceRequest.results ?? []) where f.boundingBox.width * f.boundingBox.height >= 0.0015 {
        let box = topLeft(f.boundingBox)
        guard var stats = regionStats(px, box) else { continue }
        stats["box"] = [round4(box.minX), round4(box.minY), round4(box.width), round4(box.height)]
        stats["area"] = round4(box.width * box.height)
        stats["confidence"] = round4(Double(f.confidence))
        faces.append(stats)
    }
    faces.sort { ($0["area"] as! Double) > ($1["area"] as! Double) }
    let persons = humanRequest.results ?? []
    var subject: [String: Any] = ["method": "none"]
    if let largest = faces.first?["area"] as? Double {
        let dominant = faces.filter { ($0["area"] as! Double) >= largest * 0.25 }
        let luma = subjectLuma(dominant.map { $0["luma"] as! Double })
        subject = ["method": "face", "luma": round4(luma), "lumaSRGB": round4(toSRGB(luma)), "count": dominant.count,
                   "area": round4(dominant.reduce(0) { $0 + ($1["area"] as! Double) })]
    } else if let body = persons.max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }) {
        let box = topLeft(body.boundingBox)
        if let stats = regionStats(px, CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height * 0.5), cheeks: false) {
            subject = ["method": "person", "luma": stats["luma"]!, "lumaSRGB": stats["lumaSRGB"]!,
                       "area": round4(box.width * box.height)]
        }
    }
    var result: [String: Any] = ["faces": faces, "persons": persons.count, "subject": subject]
    if let highlights = peopleHighlights(px, people: persons.map { topLeft($0.boundingBox) },
                                        faces: (faceRequest.results ?? []).map { topLeft($0.boundingBox) }) {
        result["subjectHighlights"] = highlights
    }
    return result
}

func exifFromOriginal(_ path: String) -> [String: Any]? {
    let url = URL(fileURLWithPath: path) as CFURL
    guard let src = CGImageSourceCreateWithURL(url, [kCGImageSourceShouldCache: false] as CFDictionary),
          let props = CGImageSourceCopyPropertiesAtIndex(src, 0, [kCGImageSourceShouldCache: false] as CFDictionary) as? [CFString: Any]
    else { return nil }
    let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
    let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
    var out = [String: Any]()
    if let t = exif[kCGImagePropertyExifDateTimeOriginal] as? String { out["captureTime"] = t }
    if let s = exif[kCGImagePropertyExifSubsecTimeOriginal] as? String { out["subsec"] = s }
    if let o = exif[kCGImagePropertyExifOffsetTimeOriginal] as? String { out["offset"] = o }
    if let f = exif[kCGImagePropertyExifFlash] as? Int { out["flashFired"] = (f & 1) == 1 }
    if let iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first { out["iso"] = iso }
    if let t = exif[kCGImagePropertyExifExposureTime] as? Double { out["exposureTime"] = t }
    if let n = exif[kCGImagePropertyExifFNumber] as? Double { out["fNumber"] = n }
    if let fl = exif[kCGImagePropertyExifFocalLength] as? Double { out["focalLength"] = fl }
    if let lens = exif[kCGImagePropertyExifLensModel] as? String { out["lens"] = lens }
    if let model = tiff[kCGImagePropertyTIFFModel] as? String { out["model"] = model }
    return out
}

func analyze(_ image: CGImage, original: String?) throws -> [String: Any] {
    let started = Date()
    let px = try Pixels(image)
    var out = globalStats(px)
    for (k, v) in subjectStats(image, px) { out[k] = v }
    out["version"] = 3
    out["width"] = image.width; out["height"] = image.height
    if let original, let exif = exifFromOriginal(original) { out["exif"] = exif }
    out["ms"] = Int(Date().timeIntervalSince(started) * 1000)
    return out
}

// ---- Self-test on synthetic images (no photographs needed) ----

func solidImage(_ w: Int, _ h: Int, space: CGColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!, _ fill: (Int, Int) -> (UInt8, UInt8, UInt8)) -> CGImage {
    var data = [UInt8](repeating: 255, count: w * h * 4)
    for y in 0..<h { for x in 0..<w { let (r, g, b) = fill(x, y); let i = (y * w + x) * 4; data[i] = r; data[i + 1] = g; data[i + 2] = b } }
    let provider = CGDataProvider(data: Data(data) as CFData)!
    return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                   space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                   provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
}

func selftest() -> Bool {
    var checks = [[String: Any]]()
    func check(_ name: String, _ ok: Bool, _ detail: String) { checks.append(["name": name, "ok": ok, "detail": detail]) }
    do {
        let gray = try analyze(solidImage(200, 150) { _, _ in (118, 118, 118) }, original: nil)
        let luma = gray["luma"] as! [String: Double], clip = gray["clip"] as! [String: Double]
        check("mid-grey brightness", abs(luma["median"]! - 118.0 / 255) < 0.01 && abs(luma["meanLinear"]! - 0.181) < 0.01,
              "median \(luma["median"]!) linear \(luma["meanLinear"]!)")
        check("no clipping on grey", clip["channel"]! == 0, "channel \(clip["channel"]!)")
        check("no face on grey", (gray["subject"] as! [String: Any])["method"] as! String == "none", "")
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        check("two equally prominent faces meet halfway in exposure", abs(subjectLuma([0.20, 0.05]) - 0.10) < 0.0001, "")
        check("group brightness ignores extremes", abs(subjectLuma([0.20, 0.05, 0.01, 0.50]) - 0.10) < 0.0001, "")
        let glare = try Pixels(solidImage(120, 120) { x, _ in x < 50 ? (255, 255, 255) : (172, 120, 96) })
        check("one clipped cheek uses broad fallback", regionStats(glare, unit)?["sampling"] as? String == "region", "")
        let split = try Pixels(solidImage(100, 100) { x, _ in x < 50 ? (60, 60, 60) : (145, 145, 145) })
        let mid = sqrt(toLinear(60.0 / 255) * toLinear(145.0 / 255))
        check("side-lit cheeks share equal weight", abs((regionStats(split, unit)?["luma"] as? Double ?? 0) - mid) < 0.001, "")
        for level: UInt8 in [58, 136, 205] {
            let syntheticFace = try Pixels(solidImage(120, 120) { x, y in
                if y > 76 || (x > 48 && x < 72) { return (32, 28, 30) } // beard and centre shadow
                return (level + 18, level, level - 11)
            })
            let clean = try Pixels(solidImage(120, 120) { _, _ in (level + 18, level, level - 11) })
            let sample = regionStats(syntheticFace, unit), expected = regionStats(clean, unit)
            check("cheek reading excludes centre shadow and beard at \(level)", sample?["luma"] as? Double == expected?["luma"] as? Double &&
                  sample?["lab"] as? [Double] == expected?["lab"] as? [Double] && sample != nil, "\(sample?["luma"] ?? "missing")")
        }
        let half = try analyze(solidImage(200, 150) { x, _ in x < 100 ? (255, 255, 255) : (0, 0, 0) }, original: nil)
        let hc = half["clip"] as! [String: Double]
        check("half clipped", abs(hc["channel"]! - 0.5) < 0.02 && abs(hc["deepShadow"]! - 0.5) < 0.02, "\(hc)")
        let ramp = try analyze(solidImage(256, 20) { x, _ in (UInt8(x), UInt8(x), UInt8(x)) }, original: nil)
        let curve = ramp["clipAtEV"] as! [Double]
        check("headroom curve is monotonic", zip(curve, curve.dropFirst()).allSatisfy { $0 <= $1 } && curve.last! > curve.first!,
              "\(curve.first!)…\(curve.last!)")
        let red = labFromLinear(1, 0, 0)
        check("sRGB red in CIELAB", abs(red.L - 53.24) < 0.2 && abs(red.a - 80.09) < 0.3 && abs(red.b - 67.20) < 0.3,
              "\(red.L) \(red.a) \(red.b)")
        // Exercise the tagged JPEG decode + sRGB conversion used for Lightroom previews.
        func jpegStats(_ image: CGImage) throws -> [String: Any] {
            let data = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else {
                throw NSError(domain: "TonePilot", code: 3)
            }
            CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 1.0] as CFDictionary)
            guard CGImageDestinationFinalize(dest),
                  let src = CGImageSourceCreateWithData(data, nil),
                  let decoded = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
                throw NSError(domain: "TonePilot", code: 4)
            }
            return globalStats(try Pixels(decoded))
        }
        for (name, profile) in [("sRGB", CGColorSpace.sRGB), ("Display P3", CGColorSpace.displayP3), ("Adobe RGB", CGColorSpace.adobeRGB1998)] {
            guard let space = CGColorSpace(name: profile) else {
                check("\(name) profile available", false, ""); continue
            }
            for level: UInt8 in [176, 208, 232] {
                let stats = try jpegStats(solidImage(64, 64, space: space) { _, _ in (level, level, level) })
                let whites = stats["whites"] as! [String: Double]
                check("neutral JPEG \(name) \(level)", whites["fraction"]! > 0.99 && abs(whites["a"]!) < 0.5 && abs(whites["b"]!) < 0.5,
                      "\(whites)")
            }
        }
        for (name, rgb, sign) in [("magenta", (UInt8(210), UInt8(204), UInt8(210)), 1.0),
                                  ("green", (UInt8(204), UInt8(210), UInt8(204)), -1.0)] {
            let stats = try jpegStats(solidImage(64, 64) { _, _ in rgb })
            let whites = stats["whites"] as! [String: Double]
            check("\(name) JPEG cast direction", whites["fraction"]! > 0.99 && sign * whites["a"]! > 1.5,
                  "\(whites)")
        }
        let personBox = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        let faceBox = CGRect(x: 0.4, y: 0.3, width: 0.2, height: 0.2)
        let backlit = try Pixels(solidImage(200, 200) { x, y in
            x >= 50 && x < 150 && y >= 50 && y < 150 ? (118, 118, 118) : (235, 235, 235)
        })
        let subject = peopleHighlights(backlit, people: [personBox, personBox], faces: [faceBox])!
        let subjectCurve = subject["clipAtEV"] as! [Double]
        let wholeFrame = globalStats(backlit)
        check("people highlights exclude bright background and count overlap once", subject["fraction"] as! Double == 0.25 && subjectCurve.last! == 0 &&
              (wholeFrame["clipAtEV"] as! [Double])[9] > 0.7,
              "\(subject)")
        let clothing = try Pixels(solidImage(200, 200) { x, _ in x < 100 ? (235, 235, 235) : (118, 118, 118) })
        let clothed = peopleHighlights(clothing, people: [personBox], faces: [faceBox])!
        check("white clothing retains highlight protection", (clothed["clipAtEV"] as! [Double])[9] >= 0.49, "\(clothed)")
        check("uncovered face rejects people highlight scope", peopleHighlights(backlit, people: [personBox], faces: [CGRect(x: 0, y: 0, width: 0.1, height: 0.1)]) == nil, "")
        check("missing people reject subject highlight scope", peopleHighlights(backlit, people: [], faces: [faceBox]) == nil, "")
        let grid = ramp["grid"] as! [Double]
        check("grid descriptor", grid.count == 48 && grid[0] < grid[9], "cells \(grid.count / 3)")
    } catch {
        check("analysis ran", false, error.localizedDescription)
    }
    let ok = checks.allSatisfy { $0["ok"] as! Bool }
    let data = try! JSONSerialization.data(withJSONObject: ["passed": ok, "checks": checks], options: [.sortedKeys])
    print(String(decoding: data, as: UTF8.self))
    return ok
}

// ---- Entry point ----

let args = CommandLine.arguments
if args.count == 2 && args[1] == "--selftest" { exit(selftest() ? 0 : 1) }
guard args.count == 2 || (args.count == 4 && args[2] == "--original") else {
    fputs("usage: TonePilotAnalyzer <preview.jpg> [--original <file>] | --selftest\n", stderr); exit(64)
}
guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else { fputs("preview unreadable\n", stderr); exit(1) }
do {
    let result = try analyze(image, original: args.count == 4 ? args[3] : nil)
    let data = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
    print(String(decoding: data, as: UTF8.self))
} catch {
    fputs("analysis failed: \(error.localizedDescription)\n", stderr); exit(2)
}
