import Foundation
import SwiftData

/// A recorded or imported swing video kept in Documents/SwingClips.
@Model
final class SwingClip {
    var fileName: String
    var date: Date
    var drillID: String?
    var viewRaw: String            // CameraView raw value
    var notes: String
    var duration: Double
    var fps: Double
    var swingsData: Data?          // [SwingMetrics] measured from the clip, if analysed
    var drawingsData: Data?        // [ClipDrawing] lines, angles and circles drawn on the clip

    init(fileName: String, date: Date = .now, drillID: String? = nil, view: CameraView = .faceOn,
         notes: String = "", duration: Double = 0, fps: Double = 0) {
        self.fileName = fileName
        self.date = date
        self.drillID = drillID
        self.viewRaw = view.rawValue
        self.notes = notes
        self.duration = duration
        self.fps = fps
    }

    var view: CameraView { CameraView(rawValue: viewRaw) ?? .faceOn }
    var url: URL { SwingClip.directory.appendingPathComponent(fileName) }

    static var directory: URL {
        let d = URL.documentsDirectory.appendingPathComponent("SwingClips", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
}
