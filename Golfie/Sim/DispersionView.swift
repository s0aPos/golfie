import SwiftUI
import SwiftData
import Charts
import UniformTypeIdentifiers

enum SessionScope: String, CaseIterable, Identifiable {
    case latest = "Latest", last3 = "Last 3", all = "All"
    var id: String { rawValue }
}

struct DispersionView: View {
    @Query(sort: \SimSession.date, order: .reverse) private var sessions: [SimSession]
    @Environment(\.modelContext) private var ctx
    @AppStorage("sim.hideMishits") private var hideMishits = true
    @State private var scope: SessionScope = .all
    @State private var club: String?
    @State private var showImporter = false
    @State private var draft: SimImportDraft?
    @State private var importError: String?
    @State private var pendingDelete: SimSession?

    private var scoped: [SimSession] {
        switch scope {
        case .latest: Array(sessions.prefix(1))
        case .last3: Array(sessions.prefix(3))
        case .all: sessions
        }
    }
    private var clubs: [String] {
        Array(Set(scoped.flatMap { $0.shots.map(\.club) })).sorted { SimCSV.sortKey($0) < SimCSV.sortKey($1) }
    }
    private func points(_ club: String, in s: [SimSession]) -> [DispersionPoint] {
        let pts = s.flatMap(\.shots).filter { $0.club == club }.map(\.point)
        return hideMishits ? Dispersion.withoutMishits(pts) : pts
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if sessions.isEmpty {
                    emptyCard
                } else {
                    NeuSegmented(selection: $scope, options: SessionScope.allCases.map { ($0, $0.rawValue) })
                    clubPicker
                    if let c = activeClub {
                        scatterCard(c)
                        clubStatsCard(c)
                        trendCard(c)
                    }
                    allClubsCard
                    sessionsCard
                }
            }
            .padding(20)
        }
        .neuScreen()
        .navigationTitle("Sim Dispersion")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showImporter = true } label: { Label("Import CSV", systemImage: "square.and.arrow.down") }
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText, .text]) { result in
            handleImport(result)
        }
        .sheet(item: $draft) { d in SimImportView(draft: d) { scope = .latest; club = nil } }
        .alert("Couldn't read that file", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("OK") {}
        } message: { Text(importError ?? "") }
        .confirmationDialog("Delete this session?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete session", role: .destructive) {
                if let s = pendingDelete { ctx.delete(s); try? ctx.save() }
                pendingDelete = nil
            }
        } message: { Text("Its shots are removed from every chart. This can't be undone.") }
    }

    private var activeClub: String? {
        if let club, clubs.contains(club) { return club }
        return clubs.first
    }

    // MARK: Pieces

    private var emptyCard: some View {
        NeuCard {
            Image(systemName: "scope").font(.system(size: 30)).foregroundStyle(Neu.accent)
                .frame(width: 64, height: 64).neuInset(radius: 18)
            Text("Import a sim session").font(.rounded(20, .bold))
            NeuNote("Export your session as CSV from Foresight (FSX), Uneekor (View/Refine) or SkyTrak, save it to Files, then import it here. Golfie finds the club, carry and offline columns automatically, and you can fix any it misses.")
            Button { showImporter = true } label: {
                Label("Import CSV", systemImage: "square.and.arrow.down").font(.rounded(16, .bold))
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
            }
            .buttonStyle(NeuButtonStyle(tint: Neu.accent))
            Button { SimDemo.load(into: ctx) } label: {
                Label("Load demo sessions", systemImage: "wand.and.stars").font(.rounded(14, .semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            .buttonStyle(NeuButtonStyle())
        }
    }

    private var clubPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(clubs, id: \.self) { c in
                    NeuChip(title: c, selected: activeClub == c) { club = c }
                        .frame(width: 92)
                }
            }
            .padding(.vertical, 8).padding(.horizontal, 4)
        }
    }

    private func scatterCard(_ c: String) -> some View {
        let pts = points(c, in: scoped)
        let st = Dispersion.stats(pts)
        let core = st.flatMap { $0.n >= Dispersion.minShotsForPattern ? $0.ellipse(k: DispersionStats.k68) : nil } ?? []
        let outer = st.flatMap { $0.n >= Dispersion.minShotsForPattern ? $0.ellipse(k: DispersionStats.k95) : nil } ?? []
        let xs = pts.map(\.offline) + outer.map(\.offline)
        let ys = pts.map(\.carry) + outer.map(\.carry)
        let xMax = (max(10, (xs.map(abs).max() ?? 10) * 1.1) / 10).rounded(.up) * 10 + 5   // keeps the 10-yd labels off the edge
        let yLo = (ys.min() ?? 0) - 8, yHi = (ys.max() ?? 100) + 8

        return NeuCard(padding: 14) {
            HStack {
                SectionTitle(text: "\(c) · \(pts.count) shots")
                Spacer()
                Toggle(isOn: $hideMishits) { Text("Hide mishits").font(.rounded(11, .semibold)).foregroundStyle(Neu.textSecondary) }
                    .fixedSize()
                    .controlSize(.mini)
            }
            Chart {
                RuleMark(x: .value("Target", 0)).foregroundStyle(Neu.textSecondary.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                ForEach(Array(pts.enumerated()), id: \.offset) { _, p in
                    PointMark(x: .value("Offline", p.offline), y: .value("Carry", p.carry))
                        .foregroundStyle(Neu.accent.opacity(0.75)).symbolSize(36)
                }
                if let st {
                    PointMark(x: .value("Offline", st.meanOffline), y: .value("Carry", st.meanCarry))
                        .foregroundStyle(Neu.text).symbol(.cross).symbolSize(90)
                }
            }
            .chartXScale(domain: -xMax...xMax)
            .chartYScale(domain: yLo...yHi)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { v in
                    AxisGridLine().foregroundStyle(Neu.textSecondary.opacity(0.12))
                    AxisValueLabel { if let d = v.as(Double.self) { Text(d == 0 ? "0" : String(format: "%.0f%@", abs(d), d < 0 ? "L" : "R")) } }
                        .foregroundStyle(Neu.textSecondary)
                }
            }
            .chartYAxis {
                AxisMarks { AxisGridLine().foregroundStyle(Neu.textSecondary.opacity(0.12)); AxisValueLabel().foregroundStyle(Neu.textSecondary) }
            }
            .chartOverlay { proxy in
                GeometryReader { geo in
                    if let plot = proxy.plotFrame {
                        let origin = geo[plot].origin
                        ellipsePath(outer, proxy, origin).stroke(Neu.accent.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        ellipsePath(core, proxy, origin).fill(Neu.accent.opacity(0.10))
                        ellipsePath(core, proxy, origin).stroke(Neu.accent.opacity(0.8), lineWidth: 1.5)
                    }
                }
                .allowsHitTesting(false)
            }
            .frame(height: 320)
            if pts.count < Dispersion.minShotsForPattern {
                NeuNote("Pattern ellipses appear once a club has \(Dispersion.minShotsForPattern) or more shots.")
            }
            HStack(spacing: 14) {
                legend(fill: true, "Core 68%")
                legend(fill: false, "95% of shots")
                Spacer()
                Text("Carry (yd) ↑ · offline →").font(.rounded(10)).foregroundStyle(Neu.textSecondary)
            }
        }
    }

    private func legend(fill: Bool, _ text: String) -> some View {
        HStack(spacing: 5) {
            Ellipse().fill(fill ? Neu.accent.opacity(0.25) : .clear)
                .overlay(Ellipse().stroke(Neu.accent, style: StrokeStyle(lineWidth: 1.2, dash: fill ? [] : [3, 2])))
                .frame(width: 16, height: 10)
            Text(text).font(.rounded(10, .semibold)).foregroundStyle(Neu.textSecondary)
        }
    }

    private func ellipsePath(_ e: [DispersionPoint], _ proxy: ChartProxy, _ origin: CGPoint) -> Path {
        Path { path in
            let pts = e.compactMap { p -> CGPoint? in
                proxy.position(for: (x: p.offline, y: p.carry)).map { CGPoint(x: $0.x + origin.x, y: $0.y + origin.y) }
            }
            guard let first = pts.first else { return }
            path.move(to: first)
            for p in pts.dropFirst() { path.addLine(to: p) }
            path.closeSubpath()
        }
    }

    private func clubStatsCard(_ c: String) -> some View {
        let st = Dispersion.stats(points(c, in: scoped))
        return NeuCard {
            SectionTitle(text: "\(c) pattern")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                StatTile(title: "Avg carry", value: st.map { String(format: "%.0f yd", $0.meanCarry) } ?? "—")
                StatTile(title: "Avg total", value: st?.meanTotal.map { String(format: "%.0f yd", $0) } ?? "—")
                StatTile(title: "Bias", value: st?.biasText ?? "—")
                StatTile(title: "Width 95%", value: st.flatMap { $0.n >= Dispersion.minShotsForPattern ? String(format: "%.0f yd", $0.width95) : nil } ?? "—")
                StatTile(title: "Depth 95%", value: st.flatMap { $0.n >= Dispersion.minShotsForPattern ? String(format: "%.0f yd", $0.depth95) : nil } ?? "—")
                StatTile(title: "Carry ±σ", value: st.map { String(format: "%.1f yd", $0.sdCarry) } ?? "—")
            }
            NeuNote("Width and depth hold 95% of shots: plan for a target this wide when you aim. Bias is where the middle of your pattern sits.")
        }
    }

    private func trendCard(_ c: String) -> some View {
        struct Pt: Identifiable { var id: Date { date }; var date: Date; var carry: Double; var width: Double }
        let pts: [Pt] = sessions.reversed().compactMap { s in
            guard let st = Dispersion.stats(points(c, in: [s])), st.n >= Dispersion.minShotsForPattern else { return nil }
            return Pt(date: s.date, carry: st.meanCarry, width: st.width95)
        }
        return NeuCard {
            SectionTitle(text: "\(c) trend by session")
            if pts.count < 2 {
                NeuNote("Import at least two sessions with this club to see how your pattern is changing.")
            } else {
                trendChart(pts.map { ($0.date, $0.width) }, title: "Width 95% (yd) · lower is tighter", color: Neu.accent)
                trendChart(pts.map { ($0.date, $0.carry) }, title: "Avg carry (yd)", color: Color(red: 0.36, green: 0.65, blue: 1.0))
            }
        }
    }

    private func trendChart(_ data: [(Date, Double)], title: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.rounded(12, .semibold)).foregroundStyle(Neu.textSecondary)
            Chart(Array(data.enumerated()), id: \.offset) { _, d in
                LineMark(x: .value("Date", d.0), y: .value("Value", d.1)).foregroundStyle(color).interpolationMethod(.catmullRom)
                PointMark(x: .value("Date", d.0), y: .value("Value", d.1)).foregroundStyle(color)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { AxisValueLabel(format: .dateTime.month(.abbreviated).day()).foregroundStyle(Neu.textSecondary) } }
            .chartYAxis { AxisMarks { AxisGridLine().foregroundStyle(Neu.textSecondary.opacity(0.12)); AxisValueLabel().foregroundStyle(Neu.textSecondary) } }
            .frame(height: 110)
        }
    }

    private var allClubsCard: some View {
        NeuCard {
            SectionTitle(text: "All clubs")
            HStack {
                Text("Club").frame(width: 78, alignment: .leading)
                Spacer()
                Text("Carry").frame(width: 50, alignment: .trailing)
                Text("Width").frame(width: 50, alignment: .trailing)
                Text("Bias").frame(width: 70, alignment: .trailing)
            }
            .font(.rounded(11, .bold)).foregroundStyle(Neu.textSecondary)
            ForEach(clubs, id: \.self) { c in
                let st = Dispersion.stats(points(c, in: scoped))
                Button { club = c } label: {
                    HStack {
                        Text(c).font(.rounded(14, .bold)).frame(width: 78, alignment: .leading)
                            .foregroundStyle(activeClub == c ? Neu.accent : Neu.text)
                        Spacer()
                        Text(st.map { String(format: "%.0f", $0.meanCarry) } ?? "—").frame(width: 50, alignment: .trailing)
                        Text(st.map { $0.n >= Dispersion.minShotsForPattern ? String(format: "%.0f", $0.width95) : "—" } ?? "—").frame(width: 50, alignment: .trailing)
                        Text(st.map { abs($0.meanOffline) < 0.5 ? "0" : String(format: "%.0f %@", abs($0.meanOffline), $0.meanOffline > 0 ? "R" : "L") } ?? "—")
                            .frame(width: 70, alignment: .trailing)
                    }
                    .font(.rounded(13).monospacedDigit())
                    .padding(.vertical, 8).padding(.horizontal, 10)
                    .neuInset(radius: 10)
                }
                .buttonStyle(.plain)
            }
            NeuNote("Yards. Width = left-to-right spread holding 95% of shots.")
        }
    }

    private var sessionsCard: some View {
        NeuCard {
            SectionTitle(text: "Sessions")
            ForEach(sessions) { s in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.date.formatted(date: .abbreviated, time: .shortened)).font(.rounded(14, .bold))
                        Text("\(s.source) · \(s.shots.count) shots · \(s.clubs.count) clubs").font(.rounded(12)).foregroundStyle(Neu.textSecondary)
                    }
                    Spacer()
                    Button { pendingDelete = s } label: { Image(systemName: "trash").frame(width: 36, height: 36) }
                        .buttonStyle(NeuButtonStyle(radius: 12, tint: Neu.negative))
                        .accessibilityLabel("Delete session")
                }
                .padding(10).neuRaised(radius: 14, depth: 3)
            }
        }
    }

    // MARK: Import

    private func handleImport(_ result: Result<URL, Error>) {
        switch result {
        case .failure(let e):
            importError = e.localizedDescription
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { importError = "The file couldn't be opened."; return }
            let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            guard let table = SimCSV.read(text, fileName: url.lastPathComponent) else {
                importError = "Golfie couldn't find a header row with Club and Carry columns. Make sure you exported shot data as CSV."
                return
            }
            draft = SimImportDraft(fileName: url.lastPathComponent, table: table)
        }
    }
}
