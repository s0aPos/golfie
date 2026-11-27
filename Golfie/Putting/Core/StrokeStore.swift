import Foundation
import Observation

struct StrokeRecord: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var videoFile: String?          // file name inside Clips/
    var metrics: StrokeMetrics
    var note: String = ""
    var drillID: String?
    var videoURL: URL? { videoFile.map { CameraRecorder.clipsDirectory.appendingPathComponent($0) } }
}

/// Saved strokes, persisted as JSON in the Documents folder.
@Observable
final class StrokeStore {
    var records: [StrokeRecord] = []
    private let fileURL: URL

    init(fileURL: URL = PuttingStorage.strokesFile) {
        self.fileURL = fileURL
        records = Self.read(fileURL)
    }

    private static func read(_ url: URL) -> [StrokeRecord] {
        guard let data = try? Data(contentsOf: url), let r = try? JSONDecoder().decode([StrokeRecord].self, from: data) else { return [] }
        return r
    }

    func add(_ record: StrokeRecord) { records.insert(record, at: 0); save() }

    func delete(_ ids: Set<UUID>) {
        for r in records where ids.contains(r.id) { if let u = r.videoURL { try? FileManager.default.removeItem(at: u) } }
        records.removeAll { ids.contains($0.id) }
        save()
    }

    func replace(_ record: StrokeRecord) {
        if let i = records.firstIndex(where: { $0.id == record.id }) { records[i] = record; save() }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(records) { try? data.write(to: fileURL, options: .atomic) }
    }
}

/// Runs tracking + analysis off the main thread, one clip at a time (auto-captured strokes queue up).
@Observable
final class AnalysisService {
    var isRunning = false
    var progress = 0.0
    var error: String?
    var queued = 0
    /// Short-lived message for the UI ("Practice swing ignored", …).
    var toast: String?
    private var chain: Task<Void, Never>?

    @MainActor
    func analyze(url: URL, settings: AppSettings) async -> StrokeMetrics? {
        isRunning = true; progress = 0; error = nil
        defer { isRunning = false }
        do {
            return try await Task.detached(priority: .userInitiated) { [weak self] in
                var pipeline = TrackingPipeline(settings: settings)
                pipeline.progress = { p in Task { @MainActor in self?.progress = p } }
                let tracking = try await pipeline.run(url: url)
                return try StrokeAnalyzer(settings: settings).analyze(tracking)
            }.value
        } catch {
            self.error = error.localizedDescription
            return nil
        }
    }

    /// Queues a clip. `auto` clips that turn out not to be a real putt (no ball moved, unreadable) are dropped quietly.
    @MainActor
    func submit(url: URL, settings: AppSettings, auto: Bool, tag: @escaping (inout StrokeMetrics) -> Void,
                onResult: @escaping (StrokeMetrics) -> Void, onFailure: @escaping (String) -> Void = { _ in }) {
        queued += 1
        let previous = chain
        chain = Task { @MainActor in
            await previous?.value
            defer { queued -= 1 }
            guard var m = await analyze(url: url, settings: settings) else {
                try? FileManager.default.removeItem(at: url)
                if auto { show("Couldn't read that stroke. Check the mat and stickers are in view.") } else { onFailure(error ?? "Unknown error") }
                return
            }
            if auto, settings.colors[.ball] != nil, !m.ballDetected {
                try? FileManager.default.removeItem(at: url)
                show("Practice swing, ignored")
                return
            }
            tag(&m)
            onResult(m)
        }
    }

    @MainActor
    func show(_ text: String) {
        toast = text
        Task { try? await Task.sleep(nanoseconds: 3_000_000_000); if toast == text { toast = nil } }
    }
}
