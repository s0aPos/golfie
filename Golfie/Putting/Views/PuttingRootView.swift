import SwiftUI

enum PuttingTab: String, CaseIterable, Identifiable {
    case capture = "Capture", drills = "Drills", history = "History", setup = "Setup"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .capture: "video.fill"
        case .drills: "target"
        case .history: "chart.xyaxis.line"
        case .setup: "slider.horizontal.3"
        }
    }
}

/// The putting lab (ported from PuttLab). Runs full-screen in landscape with its own side rail.
struct PuttingRootView: View {
    var onClose: () -> Void

    @State private var settings = SettingsStore()
    @State private var strokes = StrokeStore()
    @State private var drillProgress = DrillProgress()
    @State private var recorder = CameraRecorder()
    @State private var analysis = AnalysisService()
    @State private var metronome = Metronome()
    @State private var tab: PuttingTab = .capture

    var body: some View {
        HStack(spacing: 0) {
            rail
            Group {
                switch tab {
                case .capture: CaptureView()
                case .drills: DrillsView()
                case .history: HistoryView()
                case .setup: SetupView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Neu.base.ignoresSafeArea())
        .foregroundStyle(Neu.text)
        .environment(settings)
        .environment(recorder)
        .environment(strokes)
        .environment(analysis)
        .environment(metronome)
        .environment(drillProgress)
        .tint(Neu.accent)
        .onAppear { OrientationLock.set(.landscape) }
    }

    private var rail: some View {
        VStack(spacing: 14) {
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).frame(width: 44, height: 44)
            }
            .buttonStyle(NeuButtonStyle(radius: 22))
            .accessibilityLabel("Close putting lab")
            .padding(.bottom, 6)

            ForEach(PuttingTab.allCases) { t in
                Button { tab = t } label: {
                    VStack(spacing: 3) {
                        Image(systemName: t.icon).font(.system(size: 17, weight: .semibold))
                        Text(t.rawValue).font(.rounded(9, .semibold))
                    }
                    .frame(width: 58, height: 54)
                    .foregroundStyle(tab == t ? Neu.accent : Neu.textSecondary)
                    .modifier(RailSurface(selected: tab == t))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.rawValue)
                .accessibilityAddTraits(tab == t ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 10)
        .sensoryFeedback(.selection, trigger: tab)
    }

    private func close() {
        metronome.isOn = false
        recorder.stopSession()
        OrientationLock.set(.portrait)
        onClose()
    }
}

private struct RailSurface: ViewModifier {
    var selected: Bool
    func body(content: Content) -> some View {
        if selected { content.neuInset(radius: 16) } else { content.neuRaised(radius: 16, depth: 3) }
    }
}
