// Renders Golfie's 1024×1024 app icon: dark neumorphic surface, a raised "green" disc,
// an inset cup and a flag in Golfie's accent green. Usage: swift Tools/make_icon.swift Golfie/Assets.xcassets/AppIcon.appiconset/AppIcon.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let S: CGFloat = 1024
let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png")

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
// Flip so y grows downward (easier to reason about). Note: shadow offsets are NOT flipped by the CTM,
// so their y values below are negated (negative = downward).
ctx.translateBy(x: 0, y: S); ctx.scaleBy(x: 1, y: -1)

func linear(_ colors: [CGColor], _ from: CGPoint, _ to: CGPoint) {
    let g = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: nil)!
    ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

// 1. Background: soft dark diagonal gradient (iOS masks the corners itself).
linear([rgb(0x2C3039), rgb(0x1B1E24)], CGPoint(x: 0, y: 0), CGPoint(x: S, y: S))

// 2. Raised disc ("the green"): two soft shadows, light from top-left, dark to bottom-right.
let c = CGPoint(x: S / 2, y: S / 2 + 18)
let r: CGFloat = 330
let disc = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 34, height: -34), blur: 90, color: rgb(0x000000, 0.75))
ctx.setFillColor(rgb(0x252830)); ctx.fillEllipse(in: disc)
ctx.restoreGState()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: -30, height: 30), blur: 80, color: rgb(0xFFFFFF, 0.10))
ctx.setFillColor(rgb(0x252830)); ctx.fillEllipse(in: disc)
ctx.restoreGState()
// Disc face: subtle gradient for a convex feel.
ctx.saveGState()
ctx.addEllipse(in: disc); ctx.clip()
linear([rgb(0x2E323B), rgb(0x1F2228)], CGPoint(x: disc.minX, y: disc.minY), CGPoint(x: disc.maxX, y: disc.maxY))
ctx.restoreGState()
// Thin accent rim.
ctx.setStrokeColor(rgb(0x4DDE85, 0.22)); ctx.setLineWidth(6)
ctx.strokeEllipse(in: disc.insetBy(dx: 3, dy: 3))

// 3. Inset cup: dark ellipse with inner shadow, slightly below centre.
let cup = CGRect(x: c.x - 92, y: c.y + 130, width: 184, height: 74)
ctx.setFillColor(rgb(0x0E1013)); ctx.fillEllipse(in: cup)
ctx.saveGState()
ctx.addEllipse(in: cup); ctx.clip()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 18, color: rgb(0x000000, 0.9))
ctx.setStrokeColor(rgb(0x000000)); ctx.setLineWidth(22)
ctx.strokeEllipse(in: cup.insetBy(dx: -11, dy: -11))
ctx.restoreGState()
ctx.setStrokeColor(rgb(0xFFFFFF, 0.10)); ctx.setLineWidth(3)
ctx.strokeEllipse(in: cup)

// 4. Flagpole rising from the cup.
let poleX = c.x - 6
let poleBottom = cup.midY - 4
let poleTop = c.y - 255
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 10, height: -10), blur: 16, color: rgb(0x000000, 0.55))
let pole = CGRect(x: poleX - 9, y: poleTop, width: 18, height: poleBottom - poleTop)
ctx.addPath(CGPath(roundedRect: pole, cornerWidth: 9, cornerHeight: 9, transform: nil))
ctx.setFillColor(rgb(0xF2F4F7)); ctx.fillPath()
ctx.restoreGState()

// 5. Flag in Golfie's accent green, with a soft gradient and a gentle wave.
let flag = CGMutablePath()
let fx = poleX + 9, fy = poleTop + 4
flag.move(to: CGPoint(x: fx, y: fy))
flag.addCurve(to: CGPoint(x: fx + 236, y: fy + 62),
              control1: CGPoint(x: fx + 80, y: fy - 22), control2: CGPoint(x: fx + 160, y: fy + 40))
flag.addCurve(to: CGPoint(x: fx, y: fy + 150),
              control1: CGPoint(x: fx + 150, y: fy + 84), control2: CGPoint(x: fx + 70, y: fy + 120))
flag.closeSubpath()
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 14, height: -16), blur: 26, color: rgb(0x000000, 0.5))
ctx.addPath(flag); ctx.setFillColor(rgb(0x4DDE85)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(flag); ctx.clip()
linear([rgb(0x7BF0A9), rgb(0x34C46E)], CGPoint(x: fx, y: fy), CGPoint(x: fx + 200, y: fy + 150))
ctx.restoreGState()

// 6. Ball resting near the cup: small raised white sphere.
let ball = CGRect(x: c.x + 118, y: c.y + 96, width: 74, height: 74)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 10, height: -12), blur: 18, color: rgb(0x000000, 0.6))
ctx.setFillColor(rgb(0xF5F6F8)); ctx.fillEllipse(in: ball)
ctx.restoreGState()
ctx.saveGState()
ctx.addEllipse(in: ball); ctx.clip()
let rg = CGGradient(colorsSpace: cs, colors: [rgb(0xFFFFFF), rgb(0xC9CDD4)] as CFArray, locations: nil)!
ctx.drawRadialGradient(rg, startCenter: CGPoint(x: ball.minX + 24, y: ball.minY + 22), startRadius: 2,
                       endCenter: CGPoint(x: ball.midX + 6, y: ball.midY + 8), endRadius: 52, options: [.drawsAfterEndLocation])
ctx.restoreGState()

let img = ctx.makeImage()!
let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, img, nil)
CGImageDestinationFinalize(dest)
print("wrote \(out.path)")
