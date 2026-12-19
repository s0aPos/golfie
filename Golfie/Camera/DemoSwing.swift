import Foundation
import CoreGraphics

/// Pose frames for a right-handed golfer with chosen faults. Drives the demo in the Simulator and the unit tests.
struct DemoSwing {
    var fps = 30.0
    var addressTime = 1.0
    var backswing = 0.9
    var downswing = 0.3
    var finishHold = 2.3
    var topHeight = 1.0             // hands rise, in torso lengths
    var headSwayAtImpact = 0.0      // fraction of shoulder width, +x = toward target
    var hipSlideAtTop = 0.0         // fraction of shoulder width away from target
    var weightShiftAtFinish = 0.3   // fraction of shoulder width toward target
    var finishWobble = 0.0          // torso fraction amplitude at finish
    var earlyExtension = 0.0        // torso fraction toward the ball at impact (down-the-line)
    var headRise = 0.0              // torso fraction up at impact
    var spineLoss = 0.0             // degrees less forward bend at impact
    var downTheLine = false

    let torso = 0.25, shoulderW = 0.2

    func frames(startingAt t0: Double = 0) -> [PoseFrame] {
        var out: [PoseFrame] = []
        let total = addressTime + backswing + downswing + finishHold
        var t = 0.0
        while t <= total {
            out.append(frame(t, t0 + t))
            t += 1 / fps
        }
        return out
    }

    /// Phase progress 0…1 helpers.
    private func frame(_ t: Double, _ stamp: Double) -> PoseFrame {
        let bs0 = addressTime, top = bs0 + backswing, imp = top + downswing
        var handsH = 0.0, sway = 0.0, slide = 0.0, ext = 0.0, rise = 0.0, spine = 0.0, shift = 0.0, wobble = 0.0
        if t < bs0 {
        } else if t < top {
            let p = (t - bs0) / backswing
            handsH = topHeight * (1 - cos(p * .pi)) / 2
            slide = -hipSlideAtTop * p
            sway = headSwayAtImpact * p * 0.5
        } else if t < imp {
            let p = (t - top) / downswing
            handsH = topHeight * (1 - p)
            slide = -hipSlideAtTop * (1 - p)
            sway = headSwayAtImpact * (0.5 + 0.5 * p)
            ext = earlyExtension * p; rise = headRise * p; spine = spineLoss * p
            shift = weightShiftAtFinish * p * 0.3
        } else {
            let p = min(1, (t - imp) / 0.5)
            handsH = 0.9 * p
            sway = headSwayAtImpact
            shift = weightShiftAtFinish * (0.3 + 0.7 * p)
            ext = earlyExtension; rise = headRise; spine = spineLoss
            if t - imp > 0.6 { wobble = finishWobble * sin((t - imp) * 9) }
        }
        let hipsX: Double, headX: Double, neckX: Double, handsX: Double
        let baseSpine = 30.0 * .pi / 180, sp = baseSpine - spine * .pi / 180
        if downTheLine {
            // Ball toward +x: hands hang in front, neck leans toward the ball.
            hipsX = 0.45 + ext * torso
            neckX = hipsX + sin(sp) * torso
            headX = neckX + 0.03
            handsX = hipsX + 0.12
        } else {
            hipsX = 0.5 + (slide + shift) * shoulderW + wobble * torso
            neckX = 0.5 + wobble * torso * 0.5
            headX = 0.5 + sway * shoulderW
            handsX = 0.5
        }
        let hipsY = 0.40, neckY = downTheLine ? hipsY + cos(sp) * torso : hipsY + torso
        let headY = neckY + 0.07 + rise * torso
        let handsY = 0.30 + handsH * torso
        let half = downTheLine ? 0.01 : shoulderW / 2
        let j: [Joint: CGPoint] = [
            .nose: .init(x: headX, y: headY), .neck: .init(x: neckX, y: neckY),
            .leftShoulder: .init(x: neckX + half, y: neckY), .rightShoulder: .init(x: neckX - half, y: neckY),
            .leftWrist: .init(x: handsX + 0.005, y: handsY), .rightWrist: .init(x: handsX - 0.005, y: handsY),
            .leftHip: .init(x: hipsX + half * 0.7, y: hipsY), .rightHip: .init(x: hipsX - half * 0.7, y: hipsY),
            .leftAnkle: .init(x: 0.58, y: 0.05), .rightAnkle: .init(x: 0.42, y: 0.05),
        ]
        return PoseFrame(t: stamp, joints: j)
    }
}

