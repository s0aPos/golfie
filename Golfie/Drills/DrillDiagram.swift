import SwiftUI

/// A top-down setup diagram described as data. Coordinates are 0…1 across the width (x) and height (y),
/// with the target at the TOP (y = 0). A right-handed golfer stands to the LEFT of the ball, facing right.
struct DrillDiagram: Hashable, Codable {
    enum Surface: String, Hashable, Codable { case grass, green, sand, mat, fringeToGreen, bunkerToGreen }

    enum Element: Hashable {
        case ball(Double, Double)
        case tee(Double, Double)
        case coin(Double, Double)
        case hole(Double, Double)
        case flag(Double, Double)
        case stick(Double, Double, Double, Double)            // alignment stick from → to
        case line(Double, Double, Double, Double)             // chalk / sand line
        case towel(Double, Double, Double, Double)            // centre x, y, width, height
        case headcover(Double, Double)
        case zone(Double, Double, Double)                     // landing zone circle: x, y, radius (in width units)
        case ring(Double, Double, Double)                     // ring of tees around a hole
        case path([Double])                                   // arrow path, flat x,y pairs, ends with an arrowhead
        case golfer(Double, Double)                           // feet, ball to the right
        case label(String, Double, Double)
        case chair(Double, Double)
    }

    var surface: Surface
    var elements: [Element]
}

/// JSON form, e.g. {"t":"ball","x":0.47,"y":0.6} or {"t":"stick","x1":0.3,"y1":0.9,"x2":0.3,"y2":0.1}.
extension DrillDiagram.Element: Codable {
    private enum K: String, CodingKey { case t, x, y, x1, y1, x2, y2, w, h, r, pts, text }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        func v(_ k: K) throws -> Double { try c.decode(Double.self, forKey: k) }
        switch try c.decode(String.self, forKey: .t) {
        case "ball": self = .ball(try v(.x), try v(.y))
        case "tee": self = .tee(try v(.x), try v(.y))
        case "coin": self = .coin(try v(.x), try v(.y))
        case "hole": self = .hole(try v(.x), try v(.y))
        case "flag": self = .flag(try v(.x), try v(.y))
        case "headcover": self = .headcover(try v(.x), try v(.y))
        case "golfer": self = .golfer(try v(.x), try v(.y))
        case "chair": self = .chair(try v(.x), try v(.y))
        case "stick": self = .stick(try v(.x1), try v(.y1), try v(.x2), try v(.y2))
        case "line": self = .line(try v(.x1), try v(.y1), try v(.x2), try v(.y2))
        case "towel": self = .towel(try v(.x), try v(.y), try v(.w), try v(.h))
        case "zone": self = .zone(try v(.x), try v(.y), try v(.r))
        case "ring": self = .ring(try v(.x), try v(.y), try v(.r))
        case "path": self = .path(try c.decode([Double].self, forKey: .pts))
        case "label": self = .label(try c.decode(String.self, forKey: .text), try v(.x), try v(.y))
        case let other: throw DecodingError.dataCorruptedError(forKey: .t, in: c, debugDescription: "Unknown element \(other)")
        }
    }

    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: K.self)
        func pt(_ t: String, _ x: Double, _ y: Double) throws { try c.encode(t, forKey: .t); try c.encode(x, forKey: .x); try c.encode(y, forKey: .y) }
        func seg(_ t: String, _ a: Double, _ b: Double, _ cc: Double, _ dd: Double) throws {
            try c.encode(t, forKey: .t); try c.encode(a, forKey: .x1); try c.encode(b, forKey: .y1); try c.encode(cc, forKey: .x2); try c.encode(dd, forKey: .y2)
        }
        switch self {
        case .ball(let x, let y): try pt("ball", x, y)
        case .tee(let x, let y): try pt("tee", x, y)
        case .coin(let x, let y): try pt("coin", x, y)
        case .hole(let x, let y): try pt("hole", x, y)
        case .flag(let x, let y): try pt("flag", x, y)
        case .headcover(let x, let y): try pt("headcover", x, y)
        case .golfer(let x, let y): try pt("golfer", x, y)
        case .chair(let x, let y): try pt("chair", x, y)
        case .stick(let a, let b, let cc, let dd): try seg("stick", a, b, cc, dd)
        case .line(let a, let b, let cc, let dd): try seg("line", a, b, cc, dd)
        case .towel(let x, let y, let w, let h): try pt("towel", x, y); try c.encode(w, forKey: .w); try c.encode(h, forKey: .h)
        case .zone(let x, let y, let r): try pt("zone", x, y); try c.encode(r, forKey: .r)
        case .ring(let x, let y, let r): try pt("ring", x, y); try c.encode(r, forKey: .r)
        case .path(let pts): try c.encode("path", forKey: .t); try c.encode(pts, forKey: .pts)
        case .label(let text, let x, let y): try pt("label", x, y); try c.encode(text, forKey: .text)
        }
    }
}

/// Draws a `DrillDiagram` on a neumorphic inset panel.
struct DrillDiagramView: View {
    let diagram: DrillDiagram
    var showsLabels = true

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * w, y: y * h) }

            drawSurface(&ctx, size)

            for el in diagram.elements {
                switch el {
                case .zone(let x, let y, let r):
                    let c = p(x, y), rr = r * w
                    let rect = CGRect(x: c.x - rr, y: c.y - rr, width: 2 * rr, height: 2 * rr)
                    ctx.fill(Path(ellipseIn: rect), with: .color(Neu.accent.opacity(0.16)))
                    ctx.stroke(Path(ellipseIn: rect), with: .color(Neu.accent.opacity(0.85)), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                case .ring(let x, let y, let r):
                    let c = p(x, y), rr = r * w
                    for i in 0..<12 {
                        let a = Double(i) / 12 * 2 * .pi
                        teeHead(&ctx, CGPoint(x: c.x + rr * cos(a), y: c.y + rr * sin(a)), size: 3.2)
                    }
                case .line(let x1, let y1, let x2, let y2):
                    var path = Path(); path.move(to: p(x1, y1)); path.addLine(to: p(x2, y2))
                    ctx.stroke(path, with: .color(.white.opacity(0.75)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [2, 3]))
                case .towel(let x, let y, let tw, let th):
                    let rect = CGRect(x: (x - tw / 2) * w, y: (y - th / 2) * h, width: tw * w, height: th * h)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(Color(white: 0.93)))
                    var stripes = Path()
                    for i in 1...3 { let yy = rect.minY + rect.height * Double(i) / 4; stripes.move(to: CGPoint(x: rect.minX, y: yy)); stripes.addLine(to: CGPoint(x: rect.maxX, y: yy)) }
                    ctx.stroke(stripes, with: .color(Neu.accent.opacity(0.55)), lineWidth: 1)
                case .stick(let x1, let y1, let x2, let y2):
                    var path = Path(); path.move(to: p(x1, y1)); path.addLine(to: p(x2, y2))
                    ctx.stroke(path, with: .color(Color(red: 1.0, green: 0.55, blue: 0.15)), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                case .path(let pts):
                    guard pts.count >= 4 else { break }
                    var path = Path()
                    path.move(to: p(pts[0], pts[1]))
                    var i = 2
                    while i + 1 < pts.count { path.addLine(to: p(pts[i], pts[i + 1])); i += 2 }
                    ctx.stroke(path, with: .color(Neu.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [6, 4]))
                    let end = p(pts[pts.count - 2], pts[pts.count - 1]), prev = p(pts[pts.count - 4], pts[pts.count - 3])
                    let ang = atan2(end.y - prev.y, end.x - prev.x)
                    var head = Path()
                    head.move(to: end)
                    head.addLine(to: CGPoint(x: end.x - 10 * cos(ang - 0.45), y: end.y - 10 * sin(ang - 0.45)))
                    head.move(to: end)
                    head.addLine(to: CGPoint(x: end.x - 10 * cos(ang + 0.45), y: end.y - 10 * sin(ang + 0.45)))
                    ctx.stroke(head, with: .color(Neu.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                case .hole(let x, let y):
                    let c = p(x, y)
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14)), with: .color(.black.opacity(0.85)))
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 7, y: c.y - 7, width: 14, height: 14)), with: .color(.white.opacity(0.35)), lineWidth: 1)
                case .flag(let x, let y):
                    let c = p(x, y)
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - 6, y: c.y - 6, width: 12, height: 12)), with: .color(.black.opacity(0.85)))
                    var pole = Path(); pole.move(to: c); pole.addLine(to: CGPoint(x: c.x, y: c.y - 26))
                    ctx.stroke(pole, with: .color(.white), lineWidth: 1.5)
                    var flag = Path()
                    flag.move(to: CGPoint(x: c.x, y: c.y - 26)); flag.addLine(to: CGPoint(x: c.x + 14, y: c.y - 21)); flag.addLine(to: CGPoint(x: c.x, y: c.y - 16)); flag.closeSubpath()
                    ctx.fill(flag, with: .color(Neu.negative))
                case .headcover(let x, let y):
                    let c = p(x, y)
                    ctx.fill(Path(roundedRect: CGRect(x: c.x - 10, y: c.y - 7, width: 20, height: 14), cornerRadius: 6), with: .color(Color(red: 0.55, green: 0.2, blue: 0.25)))
                    ctx.stroke(Path(roundedRect: CGRect(x: c.x - 10, y: c.y - 7, width: 20, height: 14), cornerRadius: 6), with: .color(.white.opacity(0.3)), lineWidth: 1)
                case .chair(let x, let y):
                    let c = p(x, y)
                    ctx.fill(Path(roundedRect: CGRect(x: c.x - 9, y: c.y - 14, width: 18, height: 28), cornerRadius: 3), with: .color(Color(white: 0.45)))
                    ctx.fill(Path(roundedRect: CGRect(x: c.x - 13, y: c.y - 14, width: 5, height: 28), cornerRadius: 2), with: .color(Color(white: 0.3)))
                case .golfer(let x, let y):
                    let c = p(x, y)
                    for dy in [-15.0, 15.0] {
                        ctx.fill(Path(roundedRect: CGRect(x: c.x - 6, y: c.y + dy - 9, width: 12, height: 18), cornerRadius: 5), with: .color(Color(white: 0.82)))
                    }
                case .coin(let x, let y):
                    let c = p(x, y)
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9)), with: .color(Color(red: 0.95, green: 0.78, blue: 0.3)))
                case .tee(let x, let y):
                    teeHead(&ctx, p(x, y), size: 4)
                case .ball(let x, let y):
                    let c = p(x, y)
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - 5.5, y: c.y - 5.5, width: 11, height: 11)), with: .color(.white))
                    ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 5.5, y: c.y - 5.5, width: 11, height: 11)), with: .color(.black.opacity(0.25)), lineWidth: 0.8)
                case .label(let text, let x, let y):
                    if showsLabels {
                        ctx.draw(Text(text).font(.rounded(10, .bold)).foregroundColor(.white.opacity(0.9)), at: p(x, y))
                    }
                }
            }

            if showsLabels {
                ctx.draw(Text("TARGET ↑").font(.rounded(9, .heavy)).foregroundColor(.white.opacity(0.55)),
                         at: CGPoint(x: w - 32, y: 10))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Setup diagram")
    }

    private func teeHead(_ ctx: inout GraphicsContext, _ c: CGPoint, size: Double) {
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - size, y: c.y - size, width: 2 * size, height: 2 * size)), with: .color(Color(red: 1.0, green: 0.85, blue: 0.35)))
    }

    private func drawSurface(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let rect = CGRect(origin: .zero, size: size)
        ctx.clip(to: Path(rect))   // keep surfaces (e.g. the bunker) inside the panel
        let fairway = Color(red: 0.16, green: 0.33, blue: 0.21)
        let green = Color(red: 0.2, green: 0.42, blue: 0.26)
        let sand = Color(red: 0.62, green: 0.55, blue: 0.39)
        let mat = Color(red: 0.13, green: 0.27, blue: 0.18)
        switch diagram.surface {
        case .grass:
            ctx.fill(Path(rect), with: .color(fairway))
            var stripes = Path()
            for i in stride(from: 0.0, to: size.height, by: 26) where Int(i / 26) % 2 == 0 {
                stripes.addRect(CGRect(x: 0, y: i, width: size.width, height: 13))
            }
            ctx.fill(stripes, with: .color(.white.opacity(0.025)))
        case .green:
            ctx.fill(Path(rect), with: .color(green))
        case .sand:
            ctx.fill(Path(rect), with: .color(sand))
        case .mat:
            ctx.fill(Path(rect), with: .color(mat))
        case .fringeToGreen:
            ctx.fill(Path(rect), with: .color(fairway))
            ctx.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.62)), with: .color(green))
        case .bunkerToGreen:
            ctx.fill(Path(rect), with: .color(green))
            ctx.fill(Path(ellipseIn: CGRect(x: -size.width * 0.1, y: size.height * 0.58, width: size.width * 1.2, height: size.height * 0.7)), with: .color(sand))
        }
    }
}
