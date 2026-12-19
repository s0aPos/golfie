import Foundation
import AVFoundation
import UIKit
import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers

/// File and analysis helpers for swing clips.
enum ClipLibrary {
    static func duration(of url: URL) async -> Double {
        (try? await AVURLAsset(url: url).load(.duration).seconds) ?? 0
    }

    /// Display size after the track's rotation is applied, and its frame rate.
    static func videoInfo(_ url: URL) async -> (size: CGSize, fps: Double, orientation: CGImagePropertyOrientation) {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (size, t, fps) = try? await track.load(.naturalSize, .preferredTransform, .nominalFrameRate) else {
            return (CGSize(width: 9, height: 16), 30, .up)
        }
        let angle = atan2(t.b, t.a) * 180 / .pi
        let o: CGImagePropertyOrientation
        switch Int(angle.rounded()) {
        case 90: o = .right
        case -90: o = .left
        case 180, -180: o = .down
        default: o = .up
        }
        let shown = (o == .left || o == .right) ? CGSize(width: size.height, height: size.width) : size
        return (shown, Double(fps), o)
    }

    static func thumbnail(_ url: URL, at seconds: Double = 0.3) async -> UIImage? {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 240, height: 240)
        guard let (cg, _) = try? await gen.image(at: CMTime(seconds: seconds, preferredTimescale: 600)) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// Runs body-pose detection through a clip (about 30 frames a second of video) and finds the swings.
    static func analyze(_ url: URL, progress: @escaping @Sendable (Double) -> Void = { _ in }) async -> (frames: [PoseFrame], swings: [SwingMetrics]) {
        let info = await videoInfo(url)
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let reader = try? AVAssetReader(asset: asset) else { return ([], []) }
        let total = (try? await asset.load(.duration).seconds) ?? 1
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange])
        out.alwaysCopiesSampleData = false
        guard reader.canAdd(out) else { return ([], []) }
        reader.add(out)
        return await Task.detached(priority: .userInitiated) {
            guard reader.startReading() else { return ([], []) }
            var frames: [PoseFrame] = []
            var start: Double?
            var lastT = -1.0
            while let sb = out.copyNextSampleBuffer() {
                let pts = CMSampleBufferGetPresentationTimeStamp(sb).seconds
                if start == nil { start = pts }
                let t = pts - (start ?? 0)
                guard t - lastT >= 1.0 / 30 - 0.002, let pb = CMSampleBufferGetImageBuffer(sb) else { continue }
                lastT = t
                if let f = PoseVision.pose(in: pb, t: t, orientation: info.orientation) { frames.append(f) }
                progress(min(1, t / max(total, 0.1)))
            }
            return (frames, SwingDetector.swings(in: frames))
        }.value
    }

    /// Deletes a clip's video file.
    static func removeFile(_ clip: SwingClip) { try? FileManager.default.removeItem(at: clip.url) }
}

/// A video picked from Photos, copied into the clips folder.
struct PickedVideo: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { SentTransferredFile($0.url) } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = SwingClip.directory.appendingPathComponent("\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: dest)
            return PickedVideo(url: dest)
        }
    }
}

extension SwingClip {
    var swings: [SwingMetrics] {
        get { swingsData.flatMap { try? JSONDecoder().decode([SwingMetrics].self, from: $0) } ?? [] }
        set { swingsData = try? JSONEncoder().encode(newValue) }
    }
    var drawings: [ClipDrawing] {
        get { drawingsData.flatMap { try? JSONDecoder().decode([ClipDrawing].self, from: $0) } ?? [] }
        set { drawingsData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }
}

// MARK: - Player

@Observable
final class ClipPlayer {
    let player: AVPlayer
    let url: URL
    var duration: Double = 0
    var time: Double = 0
    var isPlaying = false
    var rate: Float = 0.25
    var aspect: CGFloat = 9.0 / 16.0
    var fps: Double = 30
    @ObservationIgnored private var observer: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?

    init(url: URL) {
        self.url = url
        player = AVPlayer(url: url)
        player.actionAtItemEnd = .pause
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 60), queue: .main) { [weak self] t in
            self?.time = t.seconds
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player.currentItem, queue: .main) { [weak self] _ in
            self?.isPlaying = false
        }
        Task { @MainActor in
            duration = await ClipLibrary.duration(of: url)
            let info = await ClipLibrary.videoInfo(url)
            aspect = info.size.width / max(1, info.size.height)
            fps = info.fps
        }
    }

    deinit {
        if let observer { player.removeTimeObserver(observer) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    func togglePlay() {
        if isPlaying { pause(); return }
        if time >= duration - 0.05 { seek(0) }
        player.rate = rate
        isPlaying = true
    }
    func pause() { player.pause(); isPlaying = false }
    func setRate(_ r: Float) { rate = r; if isPlaying { player.rate = r } }
    func seek(_ t: Double) {
        let c = max(0, min(duration, t))
        time = c
        player.seek(to: CMTime(seconds: c, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func step(_ frames: Int) {
        pause()
        player.currentItem?.step(byCount: frames)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.time = self.player.currentTime().seconds }
    }
}

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    final class V: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    func makeUIView(context: Context) -> V {
        let v = V(); v.playerLayer.player = player; v.playerLayer.videoGravity = .resizeAspect; v.backgroundColor = .black
        return v
    }
    func updateUIView(_ v: V, context: Context) { v.playerLayer.player = player }
}

// MARK: - Drawing

/// A drawing on a clip, in coordinates normalised to the video frame (0…1, y down).
struct ClipDrawing: Codable, Identifiable, Hashable {
    enum Kind: String, Codable, CaseIterable { case line, angle, circle, free }
    var id = UUID()
    var kind: Kind
    var points: [CGPoint]
    var colorIndex = 0

    static let colors: [Color] = [Color(red: 1, green: 0.85, blue: 0.2), Color(red: 1, green: 0.35, blue: 0.35), Color(red: 0.35, green: 0.8, blue: 1), .white]
    var color: Color { Self.colors[colorIndex % Self.colors.count] }

    /// Angle at the middle point, in degrees (angle tool).
    var angle: Double? {
        guard kind == .angle, points.count == 3 else { return nil }
        let a = points[0], v = points[1], b = points[2]
        let a1 = atan2(a.y - v.y, a.x - v.x), a2 = atan2(b.y - v.y, b.x - v.x)
        var d = abs(a1 - a2) * 180 / .pi
        if d > 180 { d = 360 - d }
        return d
    }
}

extension ClipDrawing.Kind {
    var icon: String {
        switch self {
        case .line: "line.diagonal"
        case .angle: "angle"
        case .circle: "circle"
        case .free: "scribble"
        }
    }
    var label: String { rawValue.capitalized }
}

/// Draws saved shapes and lets you add new ones with the selected tool.
struct DrawingCanvas: View {
    @Binding var drawings: [ClipDrawing]
    var tool: ClipDrawing.Kind?
    var colorIndex: Int
    var aspect: CGFloat
    @State private var active: ClipDrawing?
    @State private var anglePoints: [CGPoint] = []

    var body: some View {
        GeometryReader { geo in
            let rect = SkeletonOverlay.videoRect(in: geo.size, aspect: aspect)
            Canvas { ctx, _ in
                for d in drawings + (active.map { [$0] } ?? []) { draw(d, in: rect, ctx: &ctx) }
                if !anglePoints.isEmpty {
                    draw(ClipDrawing(kind: .angle, points: anglePoints, colorIndex: colorIndex), in: rect, ctx: &ctx)
                }
            }
            .contentShape(Rectangle())
            .gesture(tool == nil ? nil : DragGesture(minimumDistance: 0).onChanged { g in
                let p = norm(g.location, rect), s = norm(g.startLocation, rect)
                switch tool! {
                case .line, .circle: active = ClipDrawing(kind: tool!, points: [s, p], colorIndex: colorIndex)
                case .free:
                    if active == nil { active = ClipDrawing(kind: .free, points: [s], colorIndex: colorIndex) }
                    active?.points.append(p)
                case .angle: break
                }
            }.onEnded { g in
                let p = norm(g.location, rect)
                if tool == .angle {
                    anglePoints.append(p)
                    if anglePoints.count == 3 { drawings.append(ClipDrawing(kind: .angle, points: anglePoints, colorIndex: colorIndex)); anglePoints = [] }
                } else if let a = active {
                    drawings.append(a); active = nil
                }
            })
        }
    }

    private func norm(_ p: CGPoint, _ r: CGRect) -> CGPoint {
        CGPoint(x: (p.x - r.minX) / max(1, r.width), y: (p.y - r.minY) / max(1, r.height))
    }

    private func draw(_ d: ClipDrawing, in r: CGRect, ctx: inout GraphicsContext) {
        func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: r.minX + p.x * r.width, y: r.minY + p.y * r.height) }
        let style = StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
        var path = Path()
        switch d.kind {
        case .line:
            guard d.points.count == 2 else { return }
            path.move(to: pt(d.points[0])); path.addLine(to: pt(d.points[1]))
        case .circle:
            guard d.points.count == 2 else { return }
            let c = pt(d.points[0]), e = pt(d.points[1])
            let rad = hypot(e.x - c.x, e.y - c.y)
            path.addEllipse(in: CGRect(x: c.x - rad, y: c.y - rad, width: rad * 2, height: rad * 2))
        case .free, .angle:
            guard let first = d.points.first else { return }
            path.move(to: pt(first)); for p in d.points.dropFirst() { path.addLine(to: pt(p)) }
            for p in d.kind == .angle ? d.points : [] {
                let c = pt(p); ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(d.color))
            }
        }
        ctx.stroke(path, with: .color(d.color), style: style)
        if let a = d.angle {
            let v = pt(d.points[1])
            ctx.draw(Text("\(Int(a.rounded()))°").font(.system(size: 15, weight: .heavy, design: .rounded)).foregroundStyle(d.color),
                     at: CGPoint(x: v.x + 26, y: v.y - 16))
        }
    }
}
