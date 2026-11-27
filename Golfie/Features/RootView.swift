import SwiftUI
import SwiftData

enum AppTab: Hashable { case home, rounds, practice, stats }

struct RootView: View {
    @State private var tab: AppTab = .home
    @State private var showStart = false
    @State private var activeRound: Round?

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case .home: HomeView(activeRound: $activeRound, showStart: $showStart, tab: $tab)
                case .rounds: RoundsView(activeRound: $activeRound)
                case .practice: PracticeView()
                case .stats: StatsView()
                }
            }
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 70) }

            NeuTabBar(tab: $tab, onStart: { showStart = true })
        }
        .neuScreen()
        .tint(Neu.accent)
        .sheet(isPresented: $showStart) {
            StartRoundView { round in
                showStart = false
                activeRound = round
            }
        }
        .fullScreenCover(item: $activeRound) { round in
            RoundEntryView(round: round)
        }
    }
}

struct NeuTabBar: View {
    @Binding var tab: AppTab
    var onStart: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            item(.home, "house.fill", "Home")
            item(.rounds, "list.bullet.rectangle.fill", "Rounds")
            startButton
            item(.practice, "scope", "Practice")
            item(.stats, "chart.xyaxis.line", "Stats")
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
    }

    private var startButton: some View {
        Button(action: onStart) {
            Image(systemName: "flag.fill")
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
        .accessibilityLabel("Start Round")
    }
}

struct PracticeView: View {
    @State private var showPutting = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Button { showPutting = true } label: { puttingCard }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Open Putting Lab")

                    NavigationLink { DispersionView() } label: {
                        NeuCard {
                            HStack(spacing: 14) {
                                Image(systemName: "scope").font(.title2).foregroundStyle(Neu.accent)
                                    .frame(width: 48, height: 48).neuInset(radius: 14)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Sim Dispersion").font(.rounded(17, .bold))
                                    Text("Import Foresight / Uneekor / SkyTrak CSV exports and see each club's shot pattern.")
                                        .font(.rounded(13)).foregroundStyle(Neu.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Neu.textSecondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    NavigationLink { DrillLibraryView() } label: {
                        NeuCard {
                            HStack(spacing: 14) {
                                Image(systemName: "list.star").font(.title2).foregroundStyle(Neu.accent)
                                    .frame(width: 48, height: 48).neuInset(radius: 14)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Drills Library").font(.rounded(17, .bold))
                                    Text("\(GolfDrillCatalog.all.count) drills for driver, irons, wedges, chipping, bunkers and putting, each with a setup diagram.")
                                        .font(.rounded(13)).foregroundStyle(Neu.textSecondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(Neu.textSecondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(20)
            }
            .neuScreen()
            .navigationTitle("Practice")
            .fullScreenCover(isPresented: $showPutting) {
                PuttingRootView { showPutting = false }
            }
        }
    }

    private var puttingCard: some View {
        NeuCard {
            HStack(spacing: 14) {
                Image(systemName: "circle.dotted.and.circle").font(.title2).foregroundStyle(Neu.accent)
                    .frame(width: 48, height: 48).neuInset(radius: 14)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Putting Lab").font(.rounded(17, .bold))
                    Text("Camera stroke analysis: face, path, strike, tempo. 28 drills with pass/fail targets.")
                        .font(.rounded(13)).foregroundStyle(Neu.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Neu.textSecondary)
            }
            HStack(spacing: 6) {
                Image(systemName: "iphone.landscape")
                Text("Opens in landscape")
            }
            .font(.rounded(11, .semibold)).foregroundStyle(Neu.accent)
        }
    }
}
