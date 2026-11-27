import SwiftUI

/// Lights the camera view translucent green once the mat and every sticker/ball are confirmed visible.
/// Otherwise shows what is missing.
struct ReadinessOverlay: View {
    @Environment(CameraRecorder.self) private var recorder

    var body: some View {
        ZStack {
            if recorder.isReady && !recorder.isRecording {
                Neu.positive.opacity(0.16)
                RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Neu.positive.opacity(0.7), lineWidth: 5)
                VStack {
                    Label("Ready: you can putt", systemImage: "checkmark.circle.fill")
                        .font(.rounded(15, .bold)).foregroundStyle(Neu.base)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(Neu.positive, in: Capsule())
                    Spacer()
                }.padding(.top, 10)
            } else if recorder.cameraAvailable && recorder.sessionRunning && !recorder.isRecording {
                VStack {
                    let problems = recorder.readiness.problems
                    Label(problems.isEmpty ? "Checking mat and stickers…" : problems.joined(separator: " · "),
                          systemImage: problems.isEmpty ? "eye" : "exclamationmark.triangle.fill")
                        .font(.rounded(12, .semibold)).foregroundStyle(problems.isEmpty ? Neu.text : Color.yellow)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .neuGlass()
                    Spacer()
                }.padding(.top, 10)
            }
        }
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.3), value: recorder.isReady)
    }
}
