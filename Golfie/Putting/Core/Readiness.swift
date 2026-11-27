import Foundation
import CoreImage
import CoreVideo

/// What the live camera can currently see, compared with what the setup says it should see.
struct Readiness: Equatable {
    var matFound = false
    var setupComplete = false
    var required: [MarkerRole] = []
    var found: [MarkerRole: Bool] = [:]

    var allGood: Bool { setupComplete && matFound && required.allSatisfy { found[$0] == true } }

    /// Human-readable list of what is still missing.
    var problems: [String] {
        if !setupComplete { return ["Finish Setup: heel + toe sticker colours"] }
        var p: [String] = []
        if !matFound { p.append("Mat not found") }
        for r in required where found[r] != true { p.append("\(r.rawValue) \(r == .ball ? "" : "sticker ")not seen".replacingOccurrences(of: "  ", with: " ")) }
        return p
    }
}

enum ReadinessChecker {
    private static let ciContext = CIContext(options: [.cacheIntermediates: false])

    /// Camera frames are YUV; the colour tools want BGRA.
    static func bgra(_ pb: CVPixelBuffer) -> CVPixelBuffer? {
        if CVPixelBufferGetPixelFormatType(pb) == kCVPixelFormatType_32BGRA { return pb }
        var out: CVPixelBuffer?
        CVPixelBufferCreate(nil, CVPixelBufferGetWidth(pb), CVPixelBufferGetHeight(pb), kCVPixelFormatType_32BGRA,
                            [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary, &out)
        guard let o = out else { return nil }
        ciContext.render(CIImage(cvPixelBuffer: pb), to: o)
        return o
    }

    static func check(_ frame: CVPixelBuffer, settings: AppSettings) -> Readiness {
        var r = Readiness()
        let colors = settings.colors
        r.setupComplete = colors[.heel] != nil && colors[.toe] != nil
        r.required = [MarkerRole.heel, .toe, .back, .ball].filter { colors[$0] != nil }
        guard let buffer = bgra(frame) else { return r }
        withPixels(buffer) { v in
            // Mat: auto-detect, else the saved corners scaled to this frame size.
            var corners: [Vec2]?
            if settings.autoDetectMat { corners = MatDetector.detect(in: v, expectedAspect: settings.matLengthMM / settings.matWidthMM) }
            if corners == nil, let saved = settings.calibration { corners = scaled(saved, toWidth: v.width, height: v.height) }
            r.matFound = corners != nil
            let poly = corners.map { expandPolygon($0, by: 1.12) }

            let s = Double(v.width) / 1920
            for role in r.required {
                guard let color = colors[role] else { continue }
                let isBall = role == .ball
                var q = BlobQuery(target: color, minArea: max(3, Int((isBall ? 120 : 10) * s * s)),
                                  maxArea: Int((isBall ? 24000 : 5000) * s * s), requireRound: isBall)
                q.polygon = poly
                r.found[role] = BlobFinder.find(in: v, q) != nil
            }
        }
        return r
    }

    static func scaled(_ cal: MatCalibration, toWidth w: Int, height h: Int) -> [Vec2] {
        guard cal.frameWidth > 0, cal.frameHeight > 0 else { return cal.corners }
        let sx = Double(w) / Double(cal.frameWidth), sy = Double(h) / Double(cal.frameHeight)
        return cal.corners.map { Vec2($0.x * sx, $0.y * sy) }
    }
}
