import SwiftUI
import PhotosUI
import CoreTransferable
import UniformTypeIdentifiers

/// A video picked from Photos, copied into the app's clips folder.
struct MovieFile: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let dest = CameraRecorder.clipsDirectory.appendingPathComponent("\(UUID().uuidString).\(received.file.pathExtension)")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: received.file, to: dest)
            return MovieFile(url: dest)
        }
    }
}

// MARK: - Setup tab

struct SetupView: View {
    @Environment(SettingsStore.self) private var store
    @Environment(CameraRecorder.self) private var recorder

    var body: some View {
        @Bindable var store = store
        @Bindable var rec = recorder
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Putting Setup").font(.rounded(28, .heavy))

                    NavigationLink { SetupWizardView() } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "viewfinder").font(.title2).foregroundStyle(Neu.accent)
                                .frame(width: 52, height: 52).neuInset(radius: 14)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Calibrate mat & stickers").font(.rounded(17, .bold))
                                Text(statusText).font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Neu.textSecondary)
                        }
                        .padding(16).neuRaised(radius: 20, depth: 5)
                    }
                    .buttonStyle(.plain)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 18, alignment: .top)], spacing: 18) {
                        NeuCard {
                            SectionTitle(text: "Camera")
                            NeuRow(title: "Auto-capture strokes") { Toggle("", isOn: $rec.autoCapture).labelsHidden() }
                            Text("Motion sensitivity").font(.rounded(13, .medium)).foregroundStyle(Neu.textSecondary)
                            NeuSegmented(selection: $rec.sensitivity, options: [(0, "High"), (1, "Medium"), (2, "Low")])
                            NeuNote("The camera watches the mat and saves a clip of each stroke by itself, including the moment just before you start moving. Raise sensitivity if strokes are missed; lower it if the phone's shake or people walking past trigger it.")
                        }

                        NeuCard {
                            SectionTitle(text: "Golfer")
                            NeuSegmented(selection: $store.settings.handedness, options: Handedness.allCases.map { ($0, $0.rawValue) })
                            Text("Target is toward the").font(.rounded(13, .medium)).foregroundStyle(Neu.textSecondary)
                            NeuSegmented(selection: $store.settings.targetDirection, options: TargetDirection.allCases.map { ($0, $0.rawValue) })
                            NeuNote(store.settings.playerAtTop
                                    ? "Stand along the TOP long edge of the mat as seen in the camera view, with the target toward the \(store.settings.targetDirection.rawValue.lowercased()) of the image."
                                    : "Stand along the BOTTOM long edge of the mat as seen in the camera view, with the target toward the \(store.settings.targetDirection.rawValue.lowercased()) of the image.")
                        }

                        NeuCard {
                            SectionTitle(text: "Mat / calibration references")
                            NeuRow(title: "Length (along the stroke)") { MMField(value: $store.settings.matLengthMM) }
                            NeuRow(title: "Width") { MMField(value: $store.settings.matWidthMM) }
                            NeuRow(title: "Ball diameter") { MMField(value: $store.settings.ballDiameterMM) }
                            NeuRow(title: "Auto-detect mat each stroke") { Toggle("", isOn: $store.settings.autoDetectMat).labelsHidden() }
                            NeuNote("Measure the outside edges of the black mat (or the rectangle formed by your four calibration sticks). Auto-detect finds the dark mat each time you record, so a hand-held phone still works; if it can't, the saved corners are used.")
                            Button {
                                let d = SyntheticStroke.demoSettings()
                                store.settings.colors = d.colors
                                store.settings.matLengthMM = d.matLengthMM
                                store.settings.matWidthMM = d.matWidthMM
                            } label: {
                                Text("Load demo setup (red / green / blue stickers, orange ball)").font(.rounded(12, .semibold))
                                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                            }
                            .buttonStyle(NeuButtonStyle(radius: 12))
                        }

                        NeuCard {
                            SectionTitle(text: "Tips")
                            tip("iphone.landscape", "Hold the phone landscape, camera pointing straight down, as high as you can while the mat still fills most of the frame.")
                            tip("circle.hexagongrid", "Stickers: heel end and toe end of the top of the putter head, plus one at the back centre. Use three different bright colours.")
                            tip("circle.fill", "Use a coloured ball (orange, yellow, pink). A white ball merges with the mat's white lines.")
                            tip("sun.max", "Bright, even light lets the camera use a fast shutter. That keeps the stickers sharp.")
                        }
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Neu.base.ignoresSafeArea())
            .foregroundStyle(Neu.text)
            .toolbar(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                }
            }
        }
    }

    private func tip(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).foregroundStyle(Neu.accent).frame(width: 34, height: 34).neuInset(radius: 10)
            NeuNote(text)
        }
    }

    private var statusText: String {
        let s = store.settings
        let roles = [MarkerRole.heel, .toe, .back, .ball].map { s.colors[$0] != nil ? "\($0.rawValue) ✓" : "\($0.rawValue) —" }.joined(separator: "  ")
        return (s.calibration != nil ? "Mat corners saved" : "No saved mat corners") + " · " + roles
    }
}

struct MMField: View {
    @Binding var value: Double
    var body: some View {
        HStack(spacing: 4) {
            TextField("mm", value: $value, format: .number.precision(.fractionLength(0...1)))
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                .font(.rounded(14, .semibold)).frame(width: 70)
            Text("mm").font(.rounded(12)).foregroundStyle(Neu.textSecondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .neuInset(radius: 10)
    }
}

// MARK: - Wizard: calibrate corners, then tap each sticker

struct FrameMap {
    var off: CGPoint
    var s: CGFloat
    func toView(_ p: Vec2) -> CGPoint { CGPoint(x: off.x + p.x * s, y: off.y + p.y * s) }
    func toImage(_ p: CGPoint) -> Vec2 { Vec2(Double((p.x - off.x) / s), Double((p.y - off.y) / s)) }
}

struct SetupWizardView: View {
    @Environment(SettingsStore.self) private var store
    @Environment(CameraRecorder.self) private var recorder
    @Environment(\.dismiss) private var dismiss

    enum Step: String, CaseIterable, Identifiable { case mat = "1 · Mat corners", stickers = "2 · Sticker colours"; var id: String { rawValue } }

    @State private var step: Step = .mat
    @State private var buffer: CVPixelBuffer?
    @State private var image: CGImage?
    @State private var corners: [Vec2] = []
    @State private var role: MarkerRole = .heel
    @State private var detections: [MarkerRole: Vec2] = [:]
    @State private var picked: PhotosPickerItem?
    @State private var message = "Capture a frame with the putter at address, ball in place and stickers visible."
    @State private var busy = false

    var body: some View {
        HStack(spacing: 12) {
            GeometryReader { geo in
                ZStack {
                    Color.black
                    if let image {
                        let iw = CGFloat(image.width), ih = CGFloat(image.height)
                        let s = min(geo.size.width / iw, geo.size.height / ih)
                        let map = FrameMap(off: CGPoint(x: (geo.size.width - iw * s) / 2, y: (geo.size.height - ih * s) / 2), s: s)
                        let toView = map.toView, toImage = map.toImage

                        Image(decorative: image, scale: 1).resizable().frame(width: iw * s, height: ih * s)
                            .position(x: geo.size.width / 2, y: geo.size.height / 2)
                            .gesture(SpatialTapGesture(coordinateSpace: .named("setup")).onEnded { v in
                                guard step == .stickers, let buffer else { return }
                                let p = toImage(v.location)
                                if let c = sampleColor(buffer, at: p) {
                                    store.settings.colors[role] = c
                                    runDetection()
                                    message = "\(role.rawValue) colour saved."
                                }
                            })
                        if corners.count == 4 {
                            Path { p in
                                p.move(to: toView(corners[0])); for c in corners.dropFirst() { p.addLine(to: toView(c)) }; p.closeSubpath()
                            }.stroke(Color.yellow, lineWidth: 2).allowsHitTesting(false)
                        }
                        if step == .mat {
                            ForEach(0..<corners.count, id: \.self) { i in
                                Circle().strokeBorder(.yellow, lineWidth: 2).background(Circle().fill(.yellow.opacity(0.25)))
                                    .frame(width: 34, height: 34)
                                    .overlay(Text(["TL", "TR", "BR", "BL"][i]).font(.system(size: 10, weight: .bold)).foregroundStyle(.white).offset(y: -26))
                                    .position(toView(corners[i]))
                                    .gesture(DragGesture(coordinateSpace: .named("setup")).onChanged { v in corners[i] = toImage(v.location) })
                            }
                        }
                        ForEach(Array(detections.keys), id: \.self) { r in
                            if let p = detections[r] {
                                Circle().strokeBorder(.white, lineWidth: 2).frame(width: 26, height: 26).position(toView(p)).allowsHitTesting(false)
                                Text(r.rawValue).font(.rounded(11, .bold)).padding(.horizontal, 4).padding(.vertical, 1).neuGlass()
                                    .position(x: toView(p).x, y: toView(p).y - 24).allowsHitTesting(false)
                            }
                        }
                    } else {
                        Text("No frame yet").font(.rounded(14)).foregroundStyle(Neu.textSecondary)
                    }
                    VStack {
                        HStack {
                            Button { dismiss() } label: {
                                Label("Setup", systemImage: "chevron.left").font(.rounded(13, .bold))
                                    .padding(.horizontal, 12).padding(.vertical, 8).neuGlass()
                            }
                            .buttonStyle(PressButtonStyle())
                            Spacer()
                        }
                        Spacer()
                    }
                    .padding(10)
                }
                .coordinateSpace(name: "setup")
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            controls.frame(width: 310)
        }
        .padding(.vertical, 10).padding(.trailing, 10)
        .background(Neu.base.ignoresSafeArea())
        .foregroundStyle(Neu.text)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { corners = []; if buffer == nil { loadSavedHint() } }
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                busy = true; defer { busy = false }
                if let movie = try? await item.loadTransferable(type: MovieFile.self) { await loadFrame(from: movie.url) }
            }
        }
    }

    private var controls: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Calibrate").font(.rounded(22, .heavy))
                NeuSegmented(selection: $step, options: Step.allCases.map { ($0, $0.rawValue) })
                NeuNote(message)

                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(text: "Frame source")
                    wizardButton("Capture from camera", "camera") { Task { await captureFromCamera() } }
                        .disabled(!recorder.cameraAvailable || busy)
                    PhotosPicker(selection: $picked, matching: .videos) {
                        Label("Choose a video…", systemImage: "photo.on.rectangle").font(.rounded(14, .semibold))
                            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                            .neuRaised(radius: 12, depth: 3)
                    }
                    .buttonStyle(.plain)
                    wizardButton("Demo frame", "wand.and.stars") { Task { await loadDemoFrame() } }.disabled(busy)
                }
                .padding(14).neuRaised(radius: 16, depth: 4)

                if step == .mat {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(text: "Mat corners")
                        NeuNote("Drag the four handles onto the corners of the mat (or onto the tips of your four calibration sticks, set out as a \(Int(store.settings.matLengthMM)) × \(Int(store.settings.matWidthMM)) mm rectangle).")
                        wizardButton("Auto-detect mat", "sparkle.magnifyingglass") { autoDetect() }.disabled(buffer == nil)
                        wizardButton("Save corners", "checkmark", tint: Neu.accent) { saveCorners() }.disabled(corners.count != 4)
                    }
                    .padding(14).neuRaised(radius: 16, depth: 4)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(text: "Tap each item in the image")
                        NeuSegmented(selection: $role, options: MarkerRole.allCases.map { ($0, $0.rawValue) })
                        ForEach(MarkerRole.allCases) { r in
                            HStack {
                                Circle().fill(swatch(r)).frame(width: 16, height: 16).overlay(Circle().stroke(.gray.opacity(0.5)))
                                Text(r.rawValue).font(.rounded(14, .medium))
                                Spacer()
                                Text(store.settings.colors[r] == nil ? "not set" : (detections[r] == nil ? "not found" : "found ✓"))
                                    .font(.rounded(12, .semibold))
                                    .foregroundStyle(store.settings.colors[r] != nil && detections[r] != nil ? Neu.positive : Neu.textSecondary)
                                if store.settings.colors[r] != nil {
                                    Button { store.settings.colors[r] = nil; runDetection() } label: { Image(systemName: "xmark.circle.fill") }
                                        .buttonStyle(.plain).foregroundStyle(Neu.textSecondary)
                                        .accessibilityLabel("Clear \(r.rawValue) colour")
                                }
                            }
                        }
                        NeuNote("Heel and toe stickers go on the ends of the face; the back sticker is optional but makes tracking steadier. Each needs a different colour.")
                        wizardButton("Test detection", "scope") { runDetection() }.disabled(buffer == nil)
                    }
                    .padding(14).neuRaised(radius: 16, depth: 4)
                }
            }
            .padding(14)
        }
    }

    private func wizardButton(_ title: String, _ icon: String, tint: Color = Neu.text, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.rounded(14, .semibold))
                .frame(maxWidth: .infinity, alignment: .leading).padding(12)
        }
        .buttonStyle(NeuButtonStyle(radius: 12, tint: tint))
    }

    private func swatch(_ r: MarkerRole) -> Color {
        guard let c = store.settings.colors[r] else { return .clear }
        return c.isNeutral ? Color(white: c.v) : Color(hue: c.h / 360, saturation: c.s, brightness: c.v)
    }

    // MARK: actions

    private func loadSavedHint() {
        if recorder.cameraAvailable { message = "Capture a frame from the camera, or choose a video." }
        else { message = "No camera here. Choose a video from Photos, or try the demo frame." }
    }

    private func captureFromCamera() async {
        busy = true; defer { busy = false }
        message = "Capturing…"
        if let url = await recorder.recordShortClip() { await loadFrame(from: url) } else { message = "Couldn't capture a frame." }
    }

    private func loadDemoFrame() async {
        busy = true; defer { busy = false }
        message = "Rendering demo…"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("demo-setup.mp4")
        var gen = SyntheticStroke(); gen.fps = 60
        if (try? await gen.makeVideo(at: url)) != nil {
            await loadFrame(from: url, seconds: 0)
            // The demo uses its own colours; load them so the tap test works.
            store.settings.colors = SyntheticStroke.demoSettings().colors
            runDetection()
        }
    }

    private func loadFrame(from url: URL, seconds: Double = 0) async {
        do {
            let b = try await VideoFrames.firstFrame(url: url, at: seconds)
            buffer = b
            image = makeCGImage(from: b)
            detections = [:]
            let w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b)
            if let saved = store.settings.calibration, saved.frameWidth == w, saved.frameHeight == h {
                corners = saved.corners
            } else {
                corners = []
                autoDetect()
                if corners.isEmpty { corners = defaultCorners(w, h) }
            }
            runDetection()
            message = step == .mat ? "Adjust the four corner handles, then Save corners." : "Tap each sticker and the ball."
        } catch {
            message = error.localizedDescription
        }
    }

    private func defaultCorners(_ w: Int, _ h: Int) -> [Vec2] {
        let W = Double(w), H = Double(h)
        return [Vec2(W * 0.12, H * 0.28), Vec2(W * 0.88, H * 0.28), Vec2(W * 0.88, H * 0.72), Vec2(W * 0.12, H * 0.72)]
    }

    private func autoDetect() {
        guard let buffer else { return }
        let aspect = store.settings.matLengthMM / store.settings.matWidthMM
        if let c = withPixels(buffer, { MatDetector.detect(in: $0, expectedAspect: aspect) }) {
            corners = c; message = "Mat found. Fine-tune the handles if needed."
        } else {
            corners = defaultCorners(CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer))
            message = "Couldn't find the mat automatically. Drag the handles onto the corners."
        }
    }

    private func saveCorners() {
        guard let buffer, corners.count == 4 else { return }
        store.settings.calibration = MatCalibration(corners: corners, frameWidth: CVPixelBufferGetWidth(buffer), frameHeight: CVPixelBufferGetHeight(buffer))
        message = "Corners saved."
        step = .stickers
    }

    private func runDetection() {
        guard let buffer else { return }
        let poly = corners.count == 4 ? expandPolygon(corners, by: 1.12) : nil
        var found: [MarkerRole: Vec2] = [:]
        withPixels(buffer) { v in
            let s = Double(v.width) / 1920
            for (r, color) in store.settings.colors {
                let isBall = r == .ball
                var q = BlobQuery(target: color, minArea: max(3, Int((isBall ? 120 : 10) * s * s)),
                                  maxArea: Int((isBall ? 24000 : 5000) * s * s), requireRound: isBall)
                q.polygon = poly
                if let b = BlobFinder.find(in: v, q) { found[r] = b.centroid }
            }
        }
        detections = found
    }
}
