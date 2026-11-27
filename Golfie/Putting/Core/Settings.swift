import Foundation
import Observation

enum Handedness: String, Codable, CaseIterable, Identifiable {
    case right = "Right-handed", left = "Left-handed"
    var id: String { rawValue }
}

enum TargetDirection: String, Codable, CaseIterable, Identifiable {
    case right = "Right", left = "Left"
    var id: String { rawValue }
}

/// A colour sampled from a sticker (or the ball), stored as HSV.
struct ColorTarget: Codable, Equatable {
    var h: Double   // 0..360
    var s: Double   // 0..1
    var v: Double   // 0..1
    var hueTolerance: Double = 22
    var isNeutral: Bool { s < 0.2 }

    func matches(h ph: Float, s ps: Float, v pv: Float) -> Bool {
        if isNeutral {
            // White / grey objects: low saturation and similar brightness.
            return Double(ps) < 0.28 && abs(Double(pv) - v) < 0.22
        }
        guard Double(ps) > max(0.22, s * 0.45), Double(pv) > max(0.18, v * 0.4) else { return false }
        var dh = abs(Double(ph) - h)
        if dh > 180 { dh = 360 - dh }
        return dh <= hueTolerance
    }
}

enum MarkerRole: String, Codable, CaseIterable, Identifiable {
    case heel = "Heel", toe = "Toe", back = "Back", ball = "Ball"
    var id: String { rawValue }
}

/// Mat calibration: where the mat's four corners (or four calibration sticks) are in the video frame.
struct MatCalibration: Codable, Equatable {
    /// Corner order: top-left, top-right, bottom-right, bottom-left, in video pixels.
    var corners: [Vec2]
    var frameWidth: Int
    var frameHeight: Int
}

struct AppSettings: Codable, Equatable {
    /// Distance between the four calibration references, millimetres.
    var matLengthMM: Double = 920   // along the stroke / target direction (long edge)
    var matWidthMM: Double = 250
    var handedness: Handedness = .right
    var targetDirection: TargetDirection = .right
    var autoDetectMat: Bool = true
    var ballDiameterMM: Double = 42.67
    var colors: [MarkerRole: ColorTarget] = [:]
    var calibration: MatCalibration?

    /// Player stands at the top of the frame when (RH & target right) or (LH & target left).
    var playerAtTop: Bool {
        (handedness == .right) == (targetDirection == .right)
    }
}

/// Putting settings (single player). Persisted to UserDefaults.
@Observable
final class SettingsStore {
    var settings: AppSettings { didSet { save() } }

    init() {
        if let data = UserDefaults.standard.data(forKey: PuttingStorage.settingsKey),
           let s = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = s
        } else {
            settings = AppSettings()
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: PuttingStorage.settingsKey)
    }
}

/// Where putting data lives on the phone.
enum PuttingStorage {
    static let settingsKey = "putting.settings.v1"
    static let drillKey = "putting.drillCompletions.v1"
    static var strokesFile: URL { URL.documentsDirectory.appendingPathComponent("putting-strokes.json") }
}
