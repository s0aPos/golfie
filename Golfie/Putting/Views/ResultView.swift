import SwiftUI
import Charts

// MARK: - Formatting

enum Fmt {
    static func num(_ v: Double?, _ d: Int = 1, _ unit: String = "") -> String {
        guard let v else { return "—" }
        return String(format: "%.\(d)f", v) + unit
    }
    static func signed(_ v: Double?, _ d: Int = 1, _ unit: String = "") -> String {
        guard let v else { return "—" }
        return String(format: "%+.\(d)f", v) + unit
    }
    static func face(_ v: Double?) -> String {
        guard let v else { return "—" }
        if abs(v) < 0.05 { return "0.0° square" }
        return String(format: "%.1f° %@", abs(v), v > 0 ? "open" : "closed")
    }
    static func path(_ v: Double?) -> String {
        guard let v else { return "—" }
        if abs(v) < 0.05 { return "0.0° straight" }
        return String(format: "%.1f° %@", abs(v), v > 0 ? "in-to-out" : "out-to-in")
    }
    static func startLine(_ m: StrokeMetrics) -> String {
        guard let v = m.startLineRight else { return "—" }
        if abs(v) < 0.05 { return "0.0° on target" }
        return String(format: "%.1f° %@", abs(v), v > 0 ? "right" : "left")
    }
    static func mph(_ ms: Double?) -> String { ms.map { String(format: "%.1f mph", $0 * 2.23694) } ?? "—" }
    static func speed(_ ms: Double?) -> String { ms.map { String(format: "%.2f m/s (%.1f mph)", $0, $0 * 2.23694) } ?? "—" }
    static func offset(_ v: Double?) -> String {
        guard let v else { return "—" }
        if abs(v) < 0.5 { return "centred" }
        return String(format: "%.1f mm %@", abs(v), v > 0 ? "toward toe" : "toward heel")
    }
}

// MARK: - Result screen

struct ResultView: View {
    let record: StrokeRecord
    var onClose: (() -> Void)?
    private var m: StrokeMetrics { record.metrics }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                tiles
                NeuCard(padding: 12) {
                    SectionTitle(text: "Top-down stroke")
                    StrokePlot(metrics: m).frame(height: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                charts
                details
                NeuNote("Angles come from a top-down view, so very small values are estimates. For best accuracy use a mount, a coloured ball and bright even lighting. Putter stickers sit above the mat, so a high camera position reduces parallax error.")
            }
            .padding(20)
        }
        .background(Neu.base.ignoresSafeArea())
        .foregroundStyle(Neu.text)
        .navigationTitle(record.date.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Stroke analysis").font(.rounded(26, .heavy))
                Text("\(m.trace.count) frames · \(Int(m.fps)) fps · tracking \(Int(m.trackingQuality * 100))% · mat \(m.calibrationSource)")
                    .font(.rounded(12)).foregroundStyle(Neu.textSecondary)
            }
            Spacer()
            if let s = m.score {
                VStack(spacing: 0) {
                    Text("\(Int(s.rounded()))").font(.rounded(34, .heavy)).foregroundStyle(puttScoreColor(s))
                    Text("score").font(.rounded(11, .semibold)).foregroundStyle(Neu.textSecondary)
                }
                .padding(.horizontal, 18).padding(.vertical, 8)
                .neuInset(radius: 16)
            }
            if let onClose {
                Button(action: onClose) {
                    Text("Done").font(.rounded(15, .bold)).padding(.horizontal, 18).padding(.vertical, 12)
                }
                .buttonStyle(NeuButtonStyle(radius: 14, tint: Neu.accent))
            }
        }
    }

    private var tiles: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 14)], spacing: 14) {
            Tile(title: "Face at impact", value: Fmt.face(m.faceAtImpact), good: abs(m.faceAtImpact ?? 9) < 0.7)
            Tile(title: "Path (impact zone)", value: Fmt.path(m.pathImpactZone ?? m.pathAtImpact), good: abs(m.pathImpactZone ?? 9) < 1.5)
            Tile(title: "Face to path", value: Fmt.signed(m.faceToPath, 1, "°"), good: abs(m.faceToPath ?? 9) < 1)
            Tile(title: "Start line", value: Fmt.startLine(m), good: abs(m.startLineAway ?? 9) < 0.7)
            Tile(title: "Strike on face", value: Fmt.offset(m.impactOffset), good: abs(m.impactOffset ?? 99) < 4)
            Tile(title: "Putter speed", value: Fmt.mph(m.headSpeedImpact), good: nil)
            Tile(title: "Ball speed", value: Fmt.mph(m.ballSpeed), good: nil)
            Tile(title: "Tempo (back : through)", value: m.tempoRatio.map { String(format: "%.1f : 1", $0) } ?? "—", good: abs((m.tempoRatio ?? 0) - 2) < 0.5)
        }
    }

    private var charts: some View {
        HStack(spacing: 14) {
            chartCard("Putter speed (m/s)") {
                Chart {
                    ForEach(Array(m.trace.enumerated()), id: \.offset) { _, p in
                        LineMark(x: .value("t", p.t), y: .value("speed", p.speed))
                            .foregroundStyle(Color(red: 0.36, green: 0.65, blue: 1.0))
                            .interpolationMethod(.catmullRom)
                    }
                    RuleMark(x: .value("impact", m.impactTime)).foregroundStyle(Neu.negative)
                        .annotation(position: .top, alignment: .trailing) {
                            Text("impact").font(.rounded(10, .semibold)).foregroundStyle(Neu.negative)
                        }
                }
            }
            chartCard("Face angle (° open)") {
                Chart {
                    ForEach(Array(m.trace.enumerated()), id: \.offset) { _, p in
                        LineMark(x: .value("t", p.t), y: .value("face", p.face))
                            .foregroundStyle(Color.orange)
                            .interpolationMethod(.catmullRom)
                    }
                    RuleMark(y: .value("square", 0)).foregroundStyle(Neu.textSecondary.opacity(0.5))
                    RuleMark(x: .value("impact", m.impactTime)).foregroundStyle(Neu.negative)
                }
            }
        }
    }

    private func chartCard<C: View>(_ title: String, @ViewBuilder _ chart: () -> C) -> some View {
        NeuCard(padding: 14) {
            SectionTitle(text: title)
            chart()
                .chartXAxis { AxisMarks { AxisGridLine().foregroundStyle(Neu.textSecondary.opacity(0.12)); AxisValueLabel().foregroundStyle(Neu.textSecondary) } }
                .chartYAxis { AxisMarks { AxisGridLine().foregroundStyle(Neu.textSecondary.opacity(0.12)); AxisValueLabel().foregroundStyle(Neu.textSecondary) } }
                .frame(height: 150)
        }
    }

    private var details: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14, alignment: .top)], spacing: 14) {
            section("Face", [
                ("Face at address", Fmt.face(m.faceAtAddress)),
                ("Face at top of backswing", Fmt.face(m.faceAtTop)),
                ("Face at impact", Fmt.face(m.faceAtImpact)),
                ("Face avg over ±40 mm of impact", Fmt.face(m.faceImpactZoneAvg)),
                ("Face stability (σ ±40 mm)", Fmt.num(m.faceStability, 2, "°")),
                ("Face at finish", Fmt.face(m.faceAtFinish)),
                ("Rotation address → top", Fmt.signed(m.faceRotationBackswing, 1, "°")),
                ("Rotation top → impact", Fmt.signed(m.faceRotationForward, 1, "°")),
                ("Rotation rate at impact", Fmt.signed(m.faceClosingRate, 0, "°/s"))
            ])
            section("Path & arc", [
                ("Path at impact (instant)", Fmt.path(m.pathAtImpact)),
                ("Path over ±40 mm of impact", Fmt.path(m.pathImpactZone)),
                ("Face to path", Fmt.signed(m.faceToPath, 1, "°")),
                ("Stroke type", m.strokeType.isEmpty ? "—" : m.strokeType),
                ("Arc depth", Fmt.signed(m.arcDepth, 1, " mm")),
                ("Arc radius", Fmt.num(m.arcRadius, 0, " mm")),
                ("Head line vs ball centre", Fmt.signed(m.impactLineOffset, 1, " mm"))
            ])
            section("Strike & ball", [
                ("Contact point on face", Fmt.offset(m.impactOffset)),
                ("Ball start line", Fmt.startLine(m)),
                ("Start line / face angle", m.startLineFaceRatio.map { String(format: "%.0f%%", $0) } ?? "—"),
                ("Ball speed", Fmt.speed(m.ballSpeed)),
                ("Smash factor", Fmt.num(m.smashFactor, 2))
            ])
            section("Speed", [
                ("Putter speed at impact", Fmt.speed(m.headSpeedImpact)),
                ("Peak putter speed", Fmt.speed(m.peakHeadSpeed)),
                ("Peak position vs impact", Fmt.signed(m.peakSpeedFromImpact, 0, " mm")),
                ("Acceleration at impact", Fmt.signed(m.accelerationAtImpact, 1, " m/s²")),
                ("Speed lost before impact", Fmt.num(m.speedLossPercent, 0, "%"))
            ])
            section("Length & tempo", [
                ("Backswing length", Fmt.num(m.backswingLength, 0, " mm")),
                ("Follow-through length", Fmt.num(m.followLength, 0, " mm")),
                ("Through / back ratio", Fmt.num(m.lengthRatio, 2)),
                ("Backswing time", Fmt.num(m.backswingTime.map { $0 * 1000 }, 0, " ms")),
                ("Forward time to impact", Fmt.num(m.forwardTime.map { $0 * 1000 }, 0, " ms")),
                ("Tempo ratio", m.tempoRatio.map { String(format: "%.2f : 1", $0) } ?? "—"),
                ("Stroke duration", Fmt.num(m.totalTime.map { $0 * 1000 }, 0, " ms"))
            ] + (m.metronomeBPM == nil ? [] : [
                ("Metronome", "\(Int(m.metronomeBPM!)) bpm · \(m.metronomeBack ?? 0):\(m.metronomeForward ?? 0)"),
                ("Backswing in beats (target \(m.metronomeBack ?? 0))", Fmt.num(m.backBeats, 2)),
                ("Forward in beats (target \(m.metronomeForward ?? 0))", Fmt.num(m.forwardBeats, 2))
            ]))
        }
    }

    private func section(_ title: String, _ rows: [(String, String)]) -> some View {
        NeuCard(padding: 16) {
            SectionTitle(text: title)
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    HStack {
                        Text(row.0).foregroundStyle(Neu.textSecondary)
                        Spacer()
                        Text(row.1).fontWeight(.semibold).monospacedDigit()
                    }
                    .font(.rounded(13)).padding(.vertical, 7)
                    if i < rows.count - 1 { Rectangle().fill(Color.white.opacity(0.05)).frame(height: 1) }
                }
            }
        }
    }
}

struct Tile: View {
    let title: String
    let value: String
    let good: Bool?
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.rounded(12, .medium)).foregroundStyle(Neu.textSecondary)
            Text(value).font(.rounded(17, .bold)).minimumScaleFactor(0.7).lineLimit(2)
            // Never colour alone: an icon and a word carry the state too.
            if let good {
                Label(good ? "On target" : "Off target", systemImage: good ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.rounded(11, .semibold)).foregroundStyle(good ? Neu.positive : Color.orange)
            } else {
                Text(" ").font(.rounded(11))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .neuRaised(radius: 18, depth: 4)
    }
}

// MARK: - Top-down plot

/// Overhead view of the stroke in the target frame: target to the left, back of the stroke to the right, away-from-golfer upward.
struct StrokePlot: View {
    let metrics: StrokeMetrics

    var body: some View {
        Canvas { ctx, size in
            let tr = metrics.trace
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Neu.baseDeep))
            guard tr.count > 2 else { return }
            let us = tr.flatMap { [$0.heel.x, $0.toe.x, $0.u] } + metrics.ballTrace.prefix(12).map(\.x)
            let ws = tr.flatMap { [$0.heel.y, $0.toe.y, $0.w] } + [metrics.impactPoint.y]
            let umin = (us.min() ?? -100) - 60, umax = (us.max() ?? 100) + 120
            let wmid = ((ws.min() ?? 0) + (ws.max() ?? 0)) / 2
            let wspan = max(110.0, ((ws.max() ?? 50) - (ws.min() ?? -50)) + 40)
            let scale = min(size.width / (umax - umin), size.height / wspan)
            func pt(_ u: Double, _ w: Double) -> CGPoint {
                CGPoint(x: size.width / 2 - (u - (umin + umax) / 2) * scale, y: size.height / 2 - (w - wmid) * scale)
            }

            // Grid every 50 mm.
            var grid = Path()
            for u in stride(from: (umin / 50).rounded(.up) * 50, through: umax, by: 50) {
                grid.move(to: pt(u, wmid - wspan)); grid.addLine(to: pt(u, wmid + wspan))
            }
            for w in stride(from: ((wmid - wspan / 2) / 50).rounded(.up) * 50, through: wmid + wspan / 2, by: 50) {
                grid.move(to: pt(umin, w)); grid.addLine(to: pt(umax, w))
            }
            ctx.stroke(grid, with: .color(.white.opacity(0.06)), lineWidth: 1)

            // Square-face reference line through the ball (target line).
            var target = Path()
            target.move(to: pt(umin, metrics.impactPoint.y)); target.addLine(to: pt(umax, metrics.impactPoint.y))
            ctx.stroke(target, with: .color(.white.opacity(0.25)), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))

            // Face lines.
            let step = max(1, tr.count / 28)
            for (i, p) in tr.enumerated() where i % step == 0 {
                var f = Path(); f.move(to: pt(p.heel.x, p.heel.y)); f.addLine(to: pt(p.toe.x, p.toe.y))
                ctx.stroke(f, with: .color(.white.opacity(0.16)), lineWidth: 1.5)
            }
            func highlight(_ t: Double, _ color: Color, _ label: String) {
                guard let p = tr.min(by: { abs($0.t - t) < abs($1.t - t) }) else { return }
                var f = Path(); f.move(to: pt(p.heel.x, p.heel.y)); f.addLine(to: pt(p.toe.x, p.toe.y))
                ctx.stroke(f, with: .color(color), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                ctx.draw(Text(label).font(.rounded(10, .semibold)).foregroundColor(color), at: CGPoint(x: pt(p.u, p.w).x, y: pt(p.u, p.w).y + 18))
            }
            highlight(tr.first!.t, .gray, "address")
            highlight(metrics.topTime, .yellow, "top")
            highlight(metrics.impactTime, Neu.negative, "impact")

            // Head path coloured by speed.
            let vmax = max(0.1, tr.map(\.speed).max() ?? 1)
            for i in 1..<tr.count {
                var s = Path(); s.move(to: pt(tr[i - 1].u, tr[i - 1].w)); s.addLine(to: pt(tr[i].u, tr[i].w))
                let f = tr[i].speed / vmax
                ctx.stroke(s, with: .color(Color(hue: 0.62 - 0.62 * f, saturation: 0.85, brightness: 1)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            }

            // Ball.
            let r = 21.3 * scale
            let bp = pt(metrics.impactPoint.x, metrics.impactPoint.y)
            if metrics.ballTrace.count > 1 {
                var bt = Path()
                let pts = metrics.ballTrace.filter { $0.distance(to: metrics.impactPoint) < 500 }
                if let f = pts.first { bt.move(to: pt(f.x, f.y)); for p in pts.dropFirst() { bt.addLine(to: pt(p.x, p.y)) } }
                ctx.stroke(bt, with: .color(.orange.opacity(0.8)), style: StrokeStyle(lineWidth: 2, dash: [3, 3]))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: bp.x - r, y: bp.y - r, width: 2 * r, height: 2 * r)), with: .color(.white))

            // Labels.
            ctx.draw(Text("◀ TARGET").font(.rounded(11, .bold)).foregroundColor(Neu.accent), at: CGPoint(x: 44, y: 14))
            ctx.draw(Text("back ▶").font(.rounded(11)).foregroundColor(.gray), at: CGPoint(x: size.width - 34, y: 14))
            ctx.draw(Text("away from golfer ▲").font(.rounded(10)).foregroundColor(.gray), at: CGPoint(x: 70, y: size.height - 14))
        }
    }
}
