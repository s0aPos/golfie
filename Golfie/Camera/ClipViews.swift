import SwiftUI
import SwiftData
import PhotosUI

// MARK: - Player with slow motion, frame stepping, drawing and pose analysis

struct ClipPlayerView: View {
    @Bindable var clip: SwingClip
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @State private var model: ClipPlayer
    @State private var tool: ClipDrawing.Kind?
    @State private var colorIndex = 0
    @State private var drawings: [ClipDrawing] = []
    @State private var poseFrames: [PoseFrame] = []
    @State private var showSkeleton = true
    @State private var analyzing = false
    @State private var progress = 0.0
    @State private var confirmDelete = false
    @State private var comparing = false

    init(clip: SwingClip) {
        self.clip = clip
        _model = State(initialValue: ClipPlayer(url: clip.url))
    }

    private var drill: GolfDrill? { clip.drillID.flatMap { DrillStore.shared.drill(id: $0) } }
    private var currentPose: PoseFrame? {
        guard showSkeleton, !poseFrames.isEmpty else { return nil }
        let t = model.time
        guard let f = poseFrames.min(by: { abs($0.t - t) < abs($1.t - t) }), abs(f.t - t) < 0.08 else { return nil }
        return f
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ZStack {
                PlayerLayerView(player: model.player)
                SkeletonOverlay(frame: currentPose, aspect: model.aspect)
                DrawingCanvas(drawings: $drawings, tool: tool, colorIndex: colorIndex, aspect: model.aspect)
            }
            .frame(maxHeight: .infinity)
            .background(Color.black)
            controls
        }
        .background(Neu.base.ignoresSafeArea())
        .foregroundStyle(Neu.text)
        .onAppear { OrientationLock.set(.portrait); drawings = clip.drawings }
        .onDisappear { model.pause(); saveDrawings() }
        .onChange(of: drawings) { _, _ in saveDrawings() }
        .confirmationDialog("Delete this clip?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete clip", role: .destructive) {
                ClipLibrary.removeFile(clip); ctx.delete(clip); try? ctx.save(); dismiss()
            }
        } message: { Text("The video is removed from this phone. This can't be undone.") }
        .sheet(isPresented: $comparing) { ClipPickerSheet(excluding: clip) { other in compareWith = other } }
        .fullScreenCover(item: $compareWith) { other in CompareClipsView(left: clip, right: other) }
    }
    @State private var compareWith: SwingClip?

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: { Image(systemName: "chevron.down").font(.system(size: 16, weight: .bold)).frame(width: 40, height: 40) }
                .buttonStyle(NeuButtonStyle(radius: 20)).accessibilityLabel("Close")
            VStack(alignment: .leading, spacing: 1) {
                Text(drill?.name ?? "Swing clip").font(.rounded(15, .bold)).lineLimit(1)
                Text("\(clip.view.label) · \(clip.date.formatted(date: .abbreviated, time: .shortened))" + (model.fps > 50 ? " · \(Int(model.fps.rounded())) fps" : ""))
                    .font(.rounded(11)).foregroundStyle(Neu.textSecondary)
            }
            Spacer()
            Menu {
                Button { comparing = true } label: { Label("Compare with another clip", systemImage: "rectangle.split.2x1") }
                Button { analyze() } label: { Label(clip.swings.isEmpty ? "Analyze swing" : "Analyze again", systemImage: "figure.golf") }
                Toggle(isOn: $showSkeleton) { Label("Show skeleton", systemImage: "figure.stand") }
                Picker("View", selection: Binding(get: { clip.view }, set: { clip.viewRaw = $0.rawValue; try? ctx.save() })) {
                    ForEach(CameraView.allCases) { Text($0.label).tag($0) }
                }
                Button(role: .destructive) { confirmDelete = true } label: { Label("Delete clip", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 16, weight: .bold)).frame(width: 40, height: 40).neuRaised(radius: 20, depth: 4)
            }
            .accessibilityLabel("More")
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
    }

    private var controls: some View {
        VStack(spacing: 12) {
            if analyzing {
                ProgressView(value: progress) { Text("Finding your body in each frame…").font(.rounded(12)) }.tint(Neu.accent)
            } else if !clip.swings.isEmpty {
                swingStrip
            }
            // Scrubber
            HStack(spacing: 10) {
                Text(String(format: "%.2fs", model.time)).font(.rounded(11).monospacedDigit()).foregroundStyle(Neu.textSecondary).frame(width: 48)
                Slider(value: Binding(get: { model.time }, set: { model.pause(); model.seek($0) }), in: 0...max(0.01, model.duration))
                    .tint(Neu.accent)
                Text(String(format: "%.2fs", model.duration)).font(.rounded(11).monospacedDigit()).foregroundStyle(Neu.textSecondary).frame(width: 48)
            }
            HStack(spacing: 10) {
                Button { model.step(-1) } label: { Image(systemName: "backward.frame.fill").frame(width: 44, height: 44) }
                    .buttonStyle(NeuButtonStyle(radius: 14)).accessibilityLabel("Back one frame")
                Button { model.togglePlay() } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 20, weight: .bold)).frame(width: 58, height: 44)
                }
                .buttonStyle(NeuButtonStyle(radius: 14, tint: Neu.accent)).accessibilityLabel(model.isPlaying ? "Pause" : "Play")
                Button { model.step(1) } label: { Image(systemName: "forward.frame.fill").frame(width: 44, height: 44) }
                    .buttonStyle(NeuButtonStyle(radius: 14)).accessibilityLabel("Forward one frame")
                Spacer()
                ForEach([Float(0.1), 0.25, 0.5, 1], id: \.self) { r in
                    Button { model.setRate(r) } label: {
                        Text(r == 1 ? "1×" : (r == 0.1 ? "⅒" : (r == 0.25 ? "¼" : "½"))).font(.rounded(13, .bold))
                            .frame(width: 36, height: 36)
                            .foregroundStyle(model.rate == r ? Neu.accent : Neu.text)
                            .modifier(SelectableSurface(selected: model.rate == r, radius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Speed \(r)×")
                }
            }
            // Drawing tools
            HStack(spacing: 8) {
                ForEach(ClipDrawing.Kind.allCases, id: \.self) { k in
                    Button { tool = tool == k ? nil : k } label: {
                        Image(systemName: k.icon).font(.system(size: 15, weight: .semibold)).frame(width: 40, height: 36)
                            .foregroundStyle(tool == k ? Neu.accent : Neu.text)
                            .modifier(SelectableSurface(selected: tool == k, radius: 10))
                    }
                    .buttonStyle(.plain).accessibilityLabel("Draw \(k.label)")
                }
                Button { colorIndex = (colorIndex + 1) % ClipDrawing.colors.count } label: {
                    Circle().fill(ClipDrawing.colors[colorIndex]).frame(width: 20, height: 20).frame(width: 36, height: 36).neuRaised(radius: 10, depth: 3)
                }
                .buttonStyle(.plain).accessibilityLabel("Change colour")
                Spacer()
                Button { if !drawings.isEmpty { drawings.removeLast() } } label: { Image(systemName: "arrow.uturn.backward").frame(width: 36, height: 36) }
                    .buttonStyle(NeuButtonStyle(radius: 10)).disabled(drawings.isEmpty).accessibilityLabel("Undo drawing")
                Button { drawings.removeAll() } label: { Image(systemName: "trash").frame(width: 36, height: 36) }
                    .buttonStyle(NeuButtonStyle(radius: 10)).disabled(drawings.isEmpty).accessibilityLabel("Clear drawings")
            }
            if tool == .angle { NeuNote("Tap three points: one end, the corner, the other end.") }
        }
        .padding(16)
    }

    private var swingStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(clip.swings.enumerated()), id: \.offset) { i, s in
                    Menu {
                        Button("Address") { model.pause(); model.seek(max(0, s.takeaway - 0.2)) }
                        Button("Top") { model.pause(); model.seek(s.top) }
                        Button("Impact") { model.pause(); model.seek(s.impact) }
                        Divider()
                        ForEach(PoseMetric.forView(clip.view), id: \.self) { m in
                            if let v = s[m] { Text("\(m.label): \(m.format(v))") }
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Swing \(i + 1)").font(.rounded(12, .bold))
                            Text(PoseMetric.forView(clip.view).prefix(2).compactMap { m in s[m].map { "\(m.label.split(separator: " ").first ?? ""): \(m.format($0))" } }.joined(separator: " · "))
                                .font(.rounded(10)).foregroundStyle(Neu.textSecondary)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8).neuRaised(radius: 12, depth: 3)
                    }
                }
            }
            .padding(4)
        }
    }

    private func analyze() {
        analyzing = true; progress = 0
        Task {
            let r = await ClipLibrary.analyze(clip.url) { p in Task { @MainActor in progress = p } }
            poseFrames = r.frames
            clip.swings = r.swings
            try? ctx.save()
            analyzing = false
        }
    }

    private func saveDrawings() {
        if clip.drawings != drawings { clip.drawings = drawings; try? ctx.save() }
    }
}

// MARK: - Compare two clips

struct CompareClipsView: View {
    let left: SwingClip
    let right: SwingClip
    @Environment(\.dismiss) private var dismiss
    @State private var a: ClipPlayer
    @State private var b: ClipPlayer
    @State private var offsetA = 0.0     // anchor times (e.g. impact) so both swings line up
    @State private var offsetB = 0.0
    @State private var shared = 0.0
    @State private var playing = false
    @State private var timer: Timer?

    init(left: SwingClip, right: SwingClip) {
        self.left = left; self.right = right
        _a = State(initialValue: ClipPlayer(url: left.url))
        _b = State(initialValue: ClipPlayer(url: right.url))
    }

    private var range: ClosedRange<Double> {
        let lo = -min(offsetA, offsetB)
        let hi = max(lo + 0.01, min(a.duration - offsetA, b.duration - offsetB))
        return lo...hi
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).frame(width: 40, height: 40) }
                    .buttonStyle(NeuButtonStyle(radius: 20)).accessibilityLabel("Close")
                Spacer()
                Text("Compare").font(.rounded(17, .bold))
                Spacer()
                Color.clear.frame(width: 40, height: 40)
            }
            HStack(spacing: 6) {
                pane(a, left)
                pane(b, right)
            }
            .frame(maxHeight: .infinity)
            Slider(value: Binding(get: { shared }, set: { stop(); shared = $0; sync() }), in: range).tint(Neu.accent)
            HStack(spacing: 10) {
                Button { stop(); shared -= 1 / 60; sync() } label: { Image(systemName: "backward.frame.fill").frame(width: 44, height: 44) }
                    .buttonStyle(NeuButtonStyle(radius: 14))
                Button { playing ? stop() : play() } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill").font(.system(size: 20, weight: .bold)).frame(width: 58, height: 44)
                }
                .buttonStyle(NeuButtonStyle(radius: 14, tint: Neu.accent))
                Button { stop(); shared += 1 / 60; sync() } label: { Image(systemName: "forward.frame.fill").frame(width: 44, height: 44) }
                    .buttonStyle(NeuButtonStyle(radius: 14))
                Spacer()
                Button(action: alignImpact) {
                    Label("Line up impact", systemImage: "arrow.left.and.right").font(.rounded(13, .semibold)).padding(.horizontal, 12).frame(height: 44)
                }
                .buttonStyle(NeuButtonStyle(radius: 14))
                .disabled(left.swings.isEmpty || right.swings.isEmpty)
            }
            if left.swings.isEmpty || right.swings.isEmpty {
                NeuNote("Analyze both clips to line them up at impact automatically. Or nudge each clip with its own arrows.")
            }
        }
        .padding(16)
        .background(Neu.base.ignoresSafeArea())
        .foregroundStyle(Neu.text)
        .onDisappear { stop() }
    }

    private func pane(_ p: ClipPlayer, _ clip: SwingClip) -> some View {
        VStack(spacing: 6) {
            PlayerLayerView(player: p.player).background(Color.black).clipShape(RoundedRectangle(cornerRadius: 12))
            Text(clip.date.formatted(date: .abbreviated, time: .omitted)).font(.rounded(11)).foregroundStyle(Neu.textSecondary)
            HStack(spacing: 6) {
                Button { nudge(clip === left, -1 / 60) } label: { Image(systemName: "chevron.left").frame(width: 34, height: 30) }
                    .buttonStyle(NeuButtonStyle(radius: 10)).accessibilityLabel("Nudge back")
                Button { nudge(clip === left, 1 / 60) } label: { Image(systemName: "chevron.right").frame(width: 34, height: 30) }
                    .buttonStyle(NeuButtonStyle(radius: 10)).accessibilityLabel("Nudge forward")
            }
        }
    }

    private func nudge(_ isLeft: Bool, _ d: Double) {
        stop()
        if isLeft { offsetA += d } else { offsetB += d }
        sync()
    }

    private func alignImpact() {
        guard let ia = left.swings.first?.impact, let ib = right.swings.first?.impact else { return }
        stop(); offsetA = ia; offsetB = ib; shared = -min(0.8, min(ia, ib)); sync()
    }

    private func sync() {
        shared = min(max(shared, range.lowerBound), range.upperBound)
        a.seek(offsetA + shared); b.seek(offsetB + shared)
    }

    private func play() {
        playing = true
        // Step both players together at a quarter speed so they stay in lockstep.
        timer = Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { _ in
            shared += (1 / 30) * 0.25
            if shared >= range.upperBound { stop(); return }
            sync()
        }
    }

    private func stop() { playing = false; timer?.invalidate(); timer = nil }
}

/// Pick a clip from the library.
struct ClipPickerSheet: View {
    var excluding: SwingClip? = nil
    var onPick: (SwingClip) -> Void
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SwingClip.date, order: .reverse) private var clips: [SwingClip]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(clips.filter { $0 !== excluding }) { c in
                        Button { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onPick(c) } } label: { ClipRow(clip: c) }
                            .buttonStyle(.plain)
                    }
                    if clips.count < 2 { NeuNote("Record or import another clip to compare.") }
                }
                .padding(20)
            }
            .neuScreen()
            .navigationTitle("Compare with")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationBackground(Neu.base)
    }
}

// MARK: - Library

struct ClipRow: View {
    let clip: SwingClip
    @State private var thumb: UIImage?

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let thumb { Image(uiImage: thumb).resizable().scaledToFill() } else { Color.black.overlay(Image(systemName: "video").foregroundStyle(Neu.textSecondary)) }
            }
            .frame(width: 54, height: 72).clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                Text(clip.drillID.flatMap { DrillStore.shared.drill(id: $0)?.name } ?? "Swing").font(.rounded(15, .bold))
                Text("\(clip.view.label) · \(clip.date.formatted(date: .abbreviated, time: .shortened))").font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                HStack(spacing: 6) {
                    if clip.duration > 0 { TagPill(text: String(format: "%.1fs", clip.duration)) }
                    if clip.fps >= 100 { TagPill(text: "Slow-mo", accent: true) }
                    if !clip.swings.isEmpty { TagPill(text: "\(clip.swings.count) swing\(clip.swings.count == 1 ? "" : "s")") }
                }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Neu.textSecondary)
        }
        .padding(10).neuRaised(radius: 16, depth: 4)
        .task { thumb = await ClipLibrary.thumbnail(clip.url) }
        .accessibilityElement(children: .combine)
    }
}

struct ClipsListView: View {
    @Query(sort: \SwingClip.date, order: .reverse) private var clips: [SwingClip]
    @Environment(\.modelContext) private var ctx
    @State private var playing: SwingClip?
    @State private var picked: PhotosPickerItem?
    @State private var importing = false

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                PhotosPicker(selection: $picked, matching: .videos) {
                    Label(importing ? "Importing…" : "Import from Photos", systemImage: "photo.on.rectangle").font(.rounded(15, .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 13).neuRaised(radius: 16, depth: 4)
                }
                .buttonStyle(.plain)
                if clips.isEmpty {
                    NeuCard {
                        Text("No clips yet").font(.rounded(17, .bold))
                        NeuNote("Record a swing from the Camera tab, or import a video you already have. Slow-motion videos work best.")
                    }
                }
                ForEach(clips) { c in
                    Button { playing = c } label: { ClipRow(clip: c) }.buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .neuScreen()
        .navigationTitle("Your clips")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $playing) { ClipPlayerView(clip: $0) }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            importing = true
            Task {
                if let v = try? await item.loadTransferable(type: PickedVideo.self) {
                    let info = await ClipLibrary.videoInfo(v.url)
                    let clip = SwingClip(fileName: v.url.lastPathComponent, view: .faceOn,
                                         duration: await ClipLibrary.duration(of: v.url), fps: info.fps)
                    ctx.insert(clip); try? ctx.save()
                    playing = clip
                }
                importing = false; picked = nil
            }
        }
    }
}

// MARK: - Record

struct RecordSwingView: View {
    var drill: GolfDrill?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @State private var camera = SwingCamera(maxFPS: 240)
    @State private var view: CameraView = .faceOn
    @State private var saved: SwingClip?
    @State private var saving = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if camera.available { SwingPreview(layer: camera.previewLayer).ignoresSafeArea() }
            else {
                VStack(spacing: 10) {
                    Image(systemName: "video.slash").font(.largeTitle).foregroundStyle(Neu.textSecondary)
                    Text(camera.status).font(.rounded(14)).foregroundStyle(Neu.textSecondary).multilineTextAlignment(.center)
                    NeuNote("You can still import a video from Photos in Camera › Your clips.")
                }
                .padding(40)
            }
            VStack(spacing: 12) {
                HStack {
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 16, weight: .bold)).frame(width: 42, height: 42) }
                        .neuGlass(Circle()).accessibilityLabel("Close")
                    Spacer()
                    VStack(spacing: 2) {
                        Text(drill?.name ?? "Record swing").font(.rounded(15, .bold))
                        Text(camera.formatText).font(.rounded(11)).foregroundStyle(Neu.textSecondary)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 6).neuGlass()
                    Spacer()
                    Color.clear.frame(width: 42, height: 42)
                }
                if !camera.isRecording {
                    HStack(spacing: 8) {
                        ForEach(CameraView.allCases) { v in
                            Button { view = v } label: {
                                Text(v.label).font(.rounded(13, .semibold)).padding(.horizontal, 14).padding(.vertical, 8)
                                    .foregroundStyle(view == v ? Neu.base : Neu.text)
                                    .background(Capsule().fill(view == v ? Neu.accent : .clear))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4).neuGlass()
                    if let note = drill?.camera?.note {
                        Text(note).font(.rounded(12)).foregroundStyle(Neu.text).multilineTextAlignment(.center)
                            .padding(10).neuGlass(RoundedRectangle(cornerRadius: 14))
                    }
                }
                Spacer()
                if let start = camera.recordingStarted {
                    TimelineView(.periodic(from: start, by: 0.1)) { ctx in
                        Text(String(format: "%.1f s", ctx.date.timeIntervalSince(start))).font(.rounded(16, .bold).monospacedDigit())
                            .padding(.horizontal, 14).padding(.vertical, 6).background(Capsule().fill(.red.opacity(0.8)))
                    }
                }
                Button(action: toggle) {
                    ZStack {
                        Circle().stroke(.white, lineWidth: 4).frame(width: 78, height: 78)
                        RoundedRectangle(cornerRadius: camera.isRecording ? 8 : 32).fill(.red)
                            .frame(width: camera.isRecording ? 32 : 64, height: camera.isRecording ? 32 : 64)
                    }
                }
                .disabled(!camera.available || saving)
                .accessibilityLabel(camera.isRecording ? "Stop recording" : "Start recording")
                .padding(.bottom, 10)
            }
            .padding(14)
            .foregroundStyle(Neu.text)
        }
        .statusBarHidden()
        .onAppear { OrientationLock.set(.portrait); view = drill?.camera?.view ?? .faceOn }
        .task { camera.detectPoses = false; await camera.start() }
        .onDisappear { camera.stop() }
        .fullScreenCover(item: $saved) { ClipPlayerView(clip: $0) }
    }

    private func toggle() {
        if camera.isRecording {
            saving = true
            camera.stopRecording { url in
                guard let url else { saving = false; return }
                Task {
                    let clip = SwingClip(fileName: url.lastPathComponent, drillID: drill?.id, view: view,
                                         duration: await ClipLibrary.duration(of: url), fps: camera.fps)
                    ctx.insert(clip); try? ctx.save()
                    saving = false
                    saved = clip
                }
            }
        } else {
            camera.startRecording()
        }
    }
}
