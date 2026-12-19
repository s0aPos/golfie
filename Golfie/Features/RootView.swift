import SwiftUI
import SwiftData

enum AppTab: Hashable { case today, drills, camera, progress }

struct RootView: View {
    @State private var tab: AppTab = .today
    @State private var showStart = false
    @State private var running: RunnablePlan?
    @State private var pending: RunnablePlan?   // chosen in the start sheet; shown once the sheet has gone

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case .today: TodayView(tab: $tab, startPlan: { running = $0 }, showStart: $showStart)
                case .drills: DrillsTabView(startPlan: { running = $0 })
                case .camera: CameraHomeView()
                case .progress: ProgressTabView()
                }
            }
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 70) }

            NeuTabBar(tab: $tab, onStart: { showStart = true })
        }
        .neuScreen()
        .tint(Neu.accent)
        .sheet(isPresented: $showStart, onDismiss: {
            if let p = pending { pending = nil; running = p }
        }) {
            PracticeStartView { plan in pending = plan }
        }
        .fullScreenCover(item: $running) { plan in
            SessionRunnerView(run: plan)
        }
    }
}

struct NeuTabBar: View {
    @Binding var tab: AppTab
    var onStart: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            item(.today, "sun.max.fill", "Today")
            item(.drills, "list.star", "Drills")
            startButton
            item(.camera, "camera.fill", "Camera")
            item(.progress, "chart.xyaxis.line", "Progress")
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 4)
        .neuRaised(radius: 28, depth: 6)
        .padding(.horizontal, 14)
        .padding(.bottom, 2)
    }

    private func item(_ t: AppTab, _ icon: String, _ title: String) -> some View {
        Button { tab = t } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold))
                Text(title).font(.rounded(10, .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .foregroundStyle(tab == t ? Neu.accent : Neu.textSecondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: tab)
        .accessibilityLabel(title)
        .accessibilityAddTraits(tab == t ? .isSelected : [])
    }

    private var startButton: some View {
        Button(action: onStart) {
            Image(systemName: "play.fill")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(Neu.base)
                .frame(width: 62, height: 62)
                .background(
                    Circle()
                        .fill(LinearGradient(colors: [Neu.accent, Neu.accent.opacity(0.75)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                        .shadow(color: Neu.shadow, radius: 10, x: 6, y: 6)
                        .shadow(color: Neu.highlight, radius: 10, x: -5, y: -5)
                )
        }
        .buttonStyle(.plain)
        .offset(y: -22)
        .frame(maxWidth: .infinity)
        .accessibilityLabel("Start practice")
    }
}

/// A card that links somewhere: icon, title, one line of detail, chevron.
struct NavCard: View {
    var icon: String
    var title: String
    var detail: String
    var badge: String? = nil

    var body: some View {
        NeuCard {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.title2).foregroundStyle(Neu.accent)
                    .frame(width: 48, height: 48).neuInset(radius: 14)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.rounded(17, .bold))
                    Text(detail).font(.rounded(13)).foregroundStyle(Neu.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let badge {
                        Text(badge).font(.rounded(11, .semibold)).foregroundStyle(Neu.accent)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Neu.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
