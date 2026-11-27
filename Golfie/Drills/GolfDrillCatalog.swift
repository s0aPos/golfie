import Foundation

enum DrillGroup: String, CaseIterable, Identifiable {
    case driver = "Driver", irons = "Irons", wedges = "Wedges", chipping = "Chipping", bunker = "Bunker", putting = "Putting"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .driver: "figure.golf"
        case .irons: "line.diagonal"
        case .wedges: "scope"
        case .chipping: "arrow.up.forward"
        case .bunker: "beach.umbrella"
        case .putting: "circle.circle"
        }
    }
}

enum DrillFocus: String, CaseIterable, Identifiable {
    case path = "Path", strike = "Strike", face = "Face", tempo = "Tempo", sequencing = "Sequencing",
         rotation = "Rotation", alignment = "Alignment", distance = "Distance control", trajectory = "Trajectory",
         startLine = "Start line", pressure = "Pressure game"
    var id: String { rawValue }
}

enum DrillPlace: String { case range = "Range", greenside = "Short-game area", green = "Practice green", bunker = "Bunker", home = "Home or range" }

struct GolfDrill: Identifiable, Hashable {
    let id: String
    let name: String
    let group: DrillGroup
    let focus: [DrillFocus]
    let level: Int                 // 1 beginner … 3 advanced
    let minutes: Int
    let place: DrillPlace
    let equipment: [String]
    let summary: String            // one line for the list
    let why: String                // what it fixes
    let steps: [String]
    let goal: String               // how to score it / when you've got it
    let tips: [String]
    let diagram: DrillDiagram
}

/// 40 widely used coaching drills, grouped by part of the game. Instructions are written for a right-handed golfer.
enum GolfDrillCatalog {
    typealias E = DrillDiagram.Element

    static let all: [GolfDrill] = driver + irons + wedges + chipping + bunker + putting

    static func drill(id: String) -> GolfDrill? { all.first { $0.id == id } }

    // MARK: - Driver

    static let driver: [GolfDrill] = [
        GolfDrill(id: "tee-gate-driver", name: "Tee Gate", group: .driver, focus: [.strike, .path], level: 1, minutes: 10, place: .range,
                  equipment: ["2 tees", "Driver"],
                  summary: "Swing through a gate of tees to find the centre of the face.",
                  why: "Heel and toe strikes cost more distance than almost anything else with the driver. A gate just wider than the head gives instant feedback on where you're delivering it.",
                  steps: ["Tee the ball at normal height.",
                          "Push one tee into the ground just beyond the toe of the driver and one just inside the heel, level with the ball, so the clubhead sits between them.",
                          "Leave about a ball's width of space on each side of the clubhead.",
                          "Hit shots at 70% speed without clipping either tee, then build to full speed."],
                  goal: "8 of 10 swings through the gate without touching a tee, then do it at full speed.",
                  tips: ["Spray foot powder on the face to see the strike pattern.", "Clipping the outside tee usually means an out-to-in path; the inside tee, too far in-to-out or standing too close."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.62), .tee(0.47, 0.62), .ball(0.47, 0.62), .tee(0.4, 0.62), .tee(0.54, 0.62), .label("heel", 0.4, 0.71), .label("toe", 0.54, 0.71), .path([0.47, 0.6, 0.47, 0.12])])),

        GolfDrill(id: "headcover-outside", name: "Headcover Block", group: .driver, focus: [.path], level: 2, minutes: 10, place: .range,
                  equipment: ["Headcover", "Driver"],
                  summary: "A headcover outside the ball stops an over-the-top downswing.",
                  why: "An out-to-in path causes slices and pulls. An obstacle on the outside makes you swing from the inside or hit the headcover.",
                  steps: ["Tee the ball up as normal.",
                          "Place a headcover about 3 inches beyond the ball (on the far side from you) and a few inches behind it.",
                          "Make slow swings first; the clubhead must approach from inside the headcover.",
                          "Build to full swings once you miss it every time."],
                  goal: "10 full swings in a row without touching the headcover.",
                  tips: ["Feel the trail elbow drop toward your hip at the start of the downswing.", "Move the headcover closer as you improve."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.62), .ball(0.47, 0.62), .headcover(0.58, 0.74), .path([0.42, 0.95, 0.47, 0.62, 0.52, 0.12]), .label("headcover", 0.7, 0.86)])),

        GolfDrill(id: "feet-together", name: "Feet Together", group: .driver, focus: [.tempo, .sequencing], level: 1, minutes: 10, place: .range,
                  equipment: ["Driver or 7 iron"],
                  summary: "Hit balls with your feet touching to build balance and tempo.",
                  why: "If you lurch or sway, you'll fall over. It trains a smooth, centred turn and stops you swinging with the arms alone.",
                  steps: ["Stand with your feet touching, ball in the middle of your stance.",
                          "Make three-quarter swings at about 60% effort.",
                          "Hold your finish for three seconds after every shot.",
                          "Add speed only while you can still hold the finish."],
                  goal: "Hold a balanced finish on 10 straight shots.",
                  tips: ["Tee the ball lower than usual at first.", "Great warm-up before a round."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.4, 0.62), .tee(0.47, 0.62), .ball(0.47, 0.62), .label("feet touching", 0.27, 0.36), .path([0.47, 0.6, 0.47, 0.12])])),

        GolfDrill(id: "step-through", name: "Step Drill", group: .driver, focus: [.sequencing, .rotation], level: 2, minutes: 10, place: .range,
                  equipment: ["Driver or mid-iron"],
                  summary: "Step toward the target to start the downswing from the ground up.",
                  why: "Starting down with the arms costs speed and causes casting. Stepping teaches the lower body to lead.",
                  steps: ["Set up with your feet together.",
                          "As you swing back, step your lead foot toward the target to normal width.",
                          "Let the foot plant before the arms start down.",
                          "Swing through to a full finish."],
                  goal: "Feel the step happen before the club starts down on 10 swings in a row.",
                  tips: ["Start with half swings and no ball.", "The rhythm is 'back-step-swing'."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.7), .tee(0.47, 0.62), .ball(0.47, 0.62), .path([0.3, 0.55, 0.3, 0.42]), .label("step", 0.2, 0.42), .path([0.47, 0.6, 0.47, 0.12])])),

        GolfDrill(id: "fairway-finder", name: "Fairway Finder", group: .driver, focus: [.pressure, .alignment], level: 2, minutes: 15, place: .range,
                  equipment: ["Driver", "14 balls"],
                  summary: "Play an imaginary fairway and track your hit rate like a real round.",
                  why: "Range balls without a target build bad habits. Defining a fairway trains your routine and shows your real miss.",
                  steps: ["Pick two targets on the range about 30 yards apart; they're your fairway edges.",
                          "Go through your full pre-shot routine on every ball.",
                          "Hit 14 drives, one per 'hole'.",
                          "Note each result: fairway, left or right."],
                  goal: "Beat your fairway count from last time. 8 of 14 is solid for a mid-handicapper.",
                  tips: ["Change the fairway every 3 balls like a real course.", "Your misses tell you which drill to do next."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.8), .ball(0.47, 0.8), .stick(0.3, 0.05, 0.3, 0.35), .stick(0.7, 0.05, 0.7, 0.35), .zone(0.5, 0.2, 0.17), .label("fairway", 0.5, 0.2), .path([0.47, 0.78, 0.5, 0.25])])),
    ]

    // MARK: - Irons

    static let irons: [GolfDrill] = [
        GolfDrill(id: "stick-gate", name: "Alignment Stick Gate", group: .irons, focus: [.path], level: 2, minutes: 15, place: .range,
                  equipment: ["2 alignment sticks", "7 iron"],
                  summary: "Two sticks in front of the ball create a channel for your path.",
                  why: "Path controls curve. A visible channel shows straight away whether you're swinging left or right of target.",
                  steps: ["Lay one stick on the ground along the target line, just beyond the ball.",
                          "Lay a second stick parallel, about 4 inches inside the first, starting 6 inches in front of the ball.",
                          "Hit balls so the club exits between the sticks.",
                          "Angle the gate slightly right to train a draw path, or left for a fade."],
                  goal: "10 shots that exit the gate cleanly with the ball starting on line.",
                  tips: ["Use half swings first.", "Start the gate wider and tighten it as your path improves."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.68), .ball(0.47, 0.68), .stick(0.53, 0.58, 0.53, 0.12), .stick(0.43, 0.58, 0.43, 0.12), .label("gate", 0.48, 0.08), .path([0.47, 0.66, 0.48, 0.18])])),

        GolfDrill(id: "towel-behind", name: "Towel Behind the Ball", group: .irons, focus: [.strike], level: 1, minutes: 10, place: .range,
                  equipment: ["Towel", "Mid-iron"],
                  summary: "A towel behind the ball punishes hitting the ground first.",
                  why: "Fat shots come from the low point being behind the ball. The towel is instant, painless feedback.",
                  steps: ["Fold a towel lengthwise and lay it about 4–6 inches behind the ball.",
                          "Set up normally and make half swings.",
                          "Hit the ball without touching the towel.",
                          "Move it closer to the ball as you improve."],
                  goal: "10 clean strikes in a row without brushing the towel.",
                  tips: ["Keep your chest over the ball and weight slightly forward.", "If you keep hitting the towel, shift the ball back an inch."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.55), .ball(0.47, 0.55), .towel(0.47, 0.8, 0.14, 0.09), .label("towel", 0.6, 0.8), .path([0.47, 0.53, 0.47, 0.12])])),

        GolfDrill(id: "line-drill", name: "Low-Point Line", group: .irons, focus: [.strike], level: 1, minutes: 10, place: .range,
                  equipment: ["Spray paint, chalk or a tee line", "Mid-iron"],
                  summary: "Take divots in front of a line to move your low point forward.",
                  why: "Pure iron contact means ball first, then turf. A line shows exactly where your club bottoms out.",
                  steps: ["Draw a line on the turf perpendicular to your target line.",
                          "Without a ball, make swings with divots starting on or just ahead of the line.",
                          "Then place balls on the line and keep the divots in front.",
                          "Check every divot before the next swing."],
                  goal: "8 of 10 divots starting on or ahead of the line.",
                  tips: ["Lead with the hands: the shaft leans toward the target at impact.", "Works on a mat too: a strip of tape across the mat shows the same thing."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.6), .line(0.38, 0.6, 0.58, 0.6), .ball(0.47, 0.6), .label("divots start here ↑", 0.66, 0.52), .path([0.47, 0.75, 0.47, 0.12])])),

        GolfDrill(id: "split-hands", name: "Split Hands", group: .irons, focus: [.face, .rotation], level: 2, minutes: 10, place: .home,
                  equipment: ["Mid-iron"],
                  summary: "Separate your hands on the grip to feel the club release properly.",
                  why: "It exaggerates how the forearms rotate through impact, curing a held-off face and weak slices.",
                  steps: ["Grip with your hands about 4 inches apart.",
                          "Make half swings, feeling the trail hand rotate over the lead hand after impact.",
                          "The toe should point up at waist height in the backswing and the follow-through.",
                          "Hit a few balls, then go back to your normal grip and copy the feel."],
                  goal: "Balls starting on line with a slight draw from half swings.",
                  tips: ["Keep the body turning, don't just flip the hands.", "Great for golfers who slice."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.6), .ball(0.47, 0.6), .label("hands apart", 0.3, 0.3), .path([0.42, 0.85, 0.47, 0.6, 0.45, 0.12])])),

        GolfDrill(id: "pump-drill", name: "Pump Drill", group: .irons, focus: [.sequencing, .path], level: 2, minutes: 10, place: .range,
                  equipment: ["Mid-iron"],
                  summary: "Rehearse the start of the downswing twice before hitting.",
                  why: "Most faults happen in transition. Pumping makes you feel the club drop onto plane before you commit.",
                  steps: ["Swing to the top.",
                          "Start down until your hands reach hip height, then go back to the top.",
                          "Repeat that 'pump' once more.",
                          "On the third move, swing through and hit the ball."],
                  goal: "Solid contact with a slight in-to-out path on 8 of 10 balls.",
                  tips: ["Feel the hips start each pump, not the arms.", "Keep it slow; it's a feel drill."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.6), .ball(0.47, 0.6), .label("pump ×2", 0.3, 0.3), .path([0.47, 0.6, 0.47, 0.12])])),

        GolfDrill(id: "aim-station", name: "Alignment Station", group: .irons, focus: [.alignment], level: 1, minutes: 5, place: .range,
                  equipment: ["2 alignment sticks"],
                  summary: "Two parallel sticks fix where your feet and clubface point.",
                  why: "Most amateurs aim right of target without realising. Every practice swing aimed wrong builds compensations.",
                  steps: ["Lay one stick pointing at your target, just beyond the ball.",
                          "Lay a second stick parallel to it along your toe line.",
                          "Set the clubface square to the outer stick, then set your feet to the inner one.",
                          "Use this station for every range session."],
                  goal: "Your feet, hips and shoulders all parallel to the target line on every shot.",
                  tips: ["Step behind the ball to check the sticks point at the target.", "Take a photo from behind to check shoulder alignment."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.6), .stick(0.36, 0.95, 0.36, 0.2), .stick(0.53, 0.95, 0.53, 0.05), .ball(0.47, 0.6), .flag(0.53, 0.08), .label("feet line", 0.23, 0.9), .label("target line", 0.66, 0.9)])),

        GolfDrill(id: "nine-to-three", name: "9-to-3 Swings", group: .irons, focus: [.strike, .face], level: 1, minutes: 10, place: .range,
                  equipment: ["7 or 8 iron"],
                  summary: "Waist-high to waist-high swings: the engine room of the full swing.",
                  why: "Impact happens in this zone. Owning it makes square-face, centred contact automatic.",
                  steps: ["Swing back until the lead arm is parallel to the ground (9 o'clock).",
                          "Swing through to the trail arm parallel (3 o'clock).",
                          "Keep the clubface pointing at the sky (toe up) at both positions.",
                          "Hit 20 balls with this short swing."],
                  goal: "Ball flights that start on target and fly ~50–60% of your full 7-iron distance.",
                  tips: ["Turn the chest; don't lift the arms.", "If the ball curves, check the toe-up positions."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.6), .ball(0.47, 0.6), .label("9:00", 0.6, 0.85), .label("3:00", 0.6, 0.35), .path([0.47, 0.85, 0.47, 0.35])])),

        GolfDrill(id: "chest-turn", name: "Stick Across Chest", group: .irons, focus: [.rotation], level: 1, minutes: 5, place: .home,
                  equipment: ["Alignment stick or club"],
                  summary: "Rotate with a stick across your shoulders to learn a full turn.",
                  why: "A good turn creates speed and keeps the swing on plane. The stick shows whether you're turning or tilting.",
                  steps: ["Hold a stick across your chest with arms crossed, in golf posture.",
                          "Turn back until the stick points at a spot just behind the ball.",
                          "Turn through until it points well past the target.",
                          "Keep your spine angle constant: the stick tilts but your head stays level."],
                  goal: "20 smooth turns each way while your head stays still.",
                  tips: ["Do this daily at home.", "Check in a mirror or window reflection."],
                  diagram: .init(surface: .mat, elements: [.golfer(0.45, 0.55), .stick(0.38, 0.32, 0.52, 0.78), .path([0.6, 0.75, 0.7, 0.55, 0.6, 0.35]), .label("turn", 0.75, 0.55)])),

        GolfDrill(id: "chair-drill", name: "Chair Bum Drill", group: .irons, focus: [.rotation, .strike], level: 2, minutes: 5, place: .home,
                  equipment: ["Chair", "Club"],
                  summary: "Keep your backside touching a chair to stop early extension.",
                  why: "Standing up through impact (early extension) causes thin shots, blocks and hooks.",
                  steps: ["Set up with a chair just touching your backside.",
                          "Swing back: the trail cheek should stay on the chair.",
                          "Swing through: the lead cheek moves to touch the chair.",
                          "Make slow rehearsals, then hit balls with the same feel."],
                  goal: "10 swings where you stay in contact with the chair the whole time.",
                  tips: ["A golf bag or alignment stick in the ground works on the range.", "Feel the hips turn, not slide."],
                  diagram: .init(surface: .mat, elements: [.chair(0.15, 0.6), .golfer(0.3, 0.6), .ball(0.47, 0.6), .label("chair", 0.15, 0.32), .path([0.47, 0.6, 0.47, 0.15])])),

        GolfDrill(id: "tee-ahead", name: "Tee Ahead of the Ball", group: .irons, focus: [.strike], level: 2, minutes: 10, place: .range,
                  equipment: ["Tee", "Mid-iron"],
                  summary: "Hit the ball, then clip a tee pressed into the turf in front of it.",
                  why: "It trains a descending strike with the shaft leaning forward, which compresses the ball.",
                  steps: ["Push a tee into the ground so only its head shows, 2–3 inches in front of the ball.",
                          "Hit the ball and keep swinging down to knock the tee out.",
                          "Check that the ball came first and the tee second.",
                          "Repeat until the tee comes out every time."],
                  goal: "Ball first, tee out, on 8 of 10 swings.",
                  tips: ["Hands ahead of the clubhead at impact.", "Pair with the towel drill for a full strike session."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.65), .ball(0.47, 0.65), .tee(0.47, 0.5), .label("tee", 0.55, 0.48), .path([0.47, 0.63, 0.47, 0.12])])),

        GolfDrill(id: "nine-shot", name: "Nine-Shot Drill", group: .irons, focus: [.trajectory, .face], level: 3, minutes: 20, place: .range,
                  equipment: ["7 iron", "9 balls"],
                  summary: "Hit low, mid and high draws, straights and fades.",
                  why: "Controlling curve and height means you understand face and path, which makes your stock shot reliable.",
                  steps: ["Low draw, low straight, low fade.",
                          "Mid draw, mid straight, mid fade.",
                          "High draw, high straight, high fade.",
                          "Change only one thing per shot: ball position for height, face and path for curve."],
                  goal: "Hit all 9 shapes in one round of 9 balls. Track how many you pull off.",
                  tips: ["Low: ball back, shorter finish. High: ball forward, full finish.", "This is Tiger Woods' famous practice game."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.85), .ball(0.47, 0.85), .flag(0.5, 0.12), .path([0.47, 0.83, 0.36, 0.45, 0.48, 0.16]), .path([0.47, 0.83, 0.62, 0.45, 0.52, 0.16]), .label("fade", 0.28, 0.45), .label("draw", 0.72, 0.45)])),
    ]

    // MARK: - Wedges

    static let wedges: [GolfDrill] = [
        GolfDrill(id: "wedge-clock", name: "Wedge Clock", group: .wedges, focus: [.distance], level: 2, minutes: 20, place: .range,
                  equipment: ["Your wedges", "Rangefinder"],
                  summary: "Three backswing lengths per wedge give you a distance chart.",
                  why: "Most scoring shots are partial wedges. A repeatable system beats guessing feel.",
                  steps: ["Picture your lead arm as a clock hand: 7:30, 9:00 and 10:30 backswings.",
                          "With each wedge, hit 5 balls at each length with the same tempo.",
                          "Measure the average carry of each.",
                          "Write the chart down (or put it in Notes) and keep it in your bag."],
                  goal: "A full distance chart: 3 lengths × each wedge.",
                  tips: ["Keep the follow-through matching the backswing.", "Tempo stays the same; only length changes."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.9), .ball(0.47, 0.9), .zone(0.47, 0.62, 0.05), .zone(0.47, 0.42, 0.06), .zone(0.47, 0.18, 0.07), .label("7:30", 0.62, 0.62), .label("9:00", 0.62, 0.42), .label("10:30", 0.62, 0.18)])),

        GolfDrill(id: "wedge-ladder", name: "Wedge Ladder", group: .wedges, focus: [.distance, .pressure], level: 2, minutes: 15, place: .range,
                  equipment: ["Wedge", "10 balls"],
                  summary: "Hit each ball a little further than the last, without going long.",
                  why: "Adjusting distance every shot, rather than repeating one, is how the course tests you.",
                  steps: ["Hit the first ball to 30 yards.",
                          "Each next shot must land further than the previous one but no more than 10 yards further.",
                          "Keep climbing until you reach full wedge distance.",
                          "If a shot comes up short of the last one or jumps too far, start again."],
                  goal: "Climb from 30 yards to full distance without a reset.",
                  tips: ["Also run it in reverse, coming down.", "Works on a sim using carry numbers."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.92), .ball(0.47, 0.92), .zone(0.47, 0.72, 0.03), .zone(0.47, 0.58, 0.03), .zone(0.47, 0.44, 0.03), .zone(0.47, 0.3, 0.03), .zone(0.47, 0.16, 0.03), .label("30", 0.56, 0.72), .label("40", 0.56, 0.58), .label("50", 0.56, 0.44), .label("60", 0.56, 0.3), .label("70+", 0.57, 0.16)])),

        GolfDrill(id: "landing-towel", name: "Landing Towel", group: .wedges, focus: [.distance, .trajectory], level: 1, minutes: 15, place: .greenside,
                  equipment: ["Towel", "Wedge"],
                  summary: "Pitch onto a towel to train landing spots, not targets.",
                  why: "Good pitchers pick a landing spot and let the ball release. The towel makes that spot real.",
                  steps: ["Lay a towel 15–25 yards away.",
                          "Hit pitches trying to land them on the towel.",
                          "Watch where each one finishes relative to the hole behind it.",
                          "Move the towel to a new distance every 10 balls."],
                  goal: "4 of 10 landing on the towel; most of the rest within a club length of it.",
                  tips: ["Lay a second towel to practise two trajectories.", "Learn your carry-to-roll ratio for each wedge."],
                  diagram: .init(surface: .fringeToGreen, elements: [.golfer(0.3, 0.88), .ball(0.47, 0.88), .towel(0.47, 0.45, 0.14, 0.09), .flag(0.5, 0.12), .path([0.47, 0.86, 0.47, 0.5]), .path([0.47, 0.45, 0.5, 0.17]), .label("land here", 0.65, 0.45)])),

        GolfDrill(id: "extended-shaft", name: "Extended Shaft", group: .wedges, focus: [.strike, .face], level: 2, minutes: 10, place: .range,
                  equipment: ["Alignment stick", "Wedge"],
                  summary: "A stick taped to the grip stops your wrists flipping at impact.",
                  why: "Flipping adds loft and causes thin or fat pitches. If the stick hits your side, you flipped.",
                  steps: ["Hold an alignment stick alongside the grip so it extends up past your lead hip.",
                          "Make half swings with a wedge.",
                          "Through impact, the stick should stay clear of your lead side.",
                          "Keep the chest turning so the hands and club move together."],
                  goal: "10 half swings without the stick touching your body.",
                  tips: ["Grip the stick against the club with both hands.", "Do it without a ball first."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.6), .ball(0.47, 0.6), .stick(0.42, 0.62, 0.32, 0.4), .label("stick clears lead hip", 0.33, 0.25), .path([0.47, 0.58, 0.47, 0.15])])),

        GolfDrill(id: "random-distances", name: "Random Distances", group: .wedges, focus: [.distance, .pressure], level: 3, minutes: 15, place: .range,
                  equipment: ["Wedges", "Rangefinder or partner"],
                  summary: "Never hit the same distance twice in a row.",
                  why: "Random practice transfers to the course far better than block practice.",
                  steps: ["Choose 5 targets between 40 and 100 yards.",
                          "Hit to them in a random order (or have a partner call them).",
                          "Do your full routine every shot.",
                          "Score each: within 15 feet = 1 point."],
                  goal: "Score 6 or more points out of 10 balls.",
                  tips: ["Use your wedge clock chart to choose the swing.", "Track the score over time."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.92), .ball(0.47, 0.92), .flag(0.25, 0.55), .flag(0.62, 0.35), .flag(0.4, 0.15), .flag(0.8, 0.6), .label("?", 0.5, 0.55)])),

        GolfDrill(id: "trajectory-ladder", name: "Trajectory Ladder", group: .wedges, focus: [.trajectory], level: 3, minutes: 15, place: .range,
                  equipment: ["Gap or pitching wedge"],
                  summary: "Same distance, three heights: low, mid and high.",
                  why: "Wind and pin positions need different heights. Controlling launch also sharpens strike.",
                  steps: ["Pick a target 60 yards away.",
                          "Low: ball back, hands ahead, short finish.",
                          "Mid: normal setup.",
                          "High: ball forward, more lean back, full finish. Alternate the three."],
                  goal: "Three visibly different heights finishing near the same spot.",
                  tips: ["Change the finish height to match the flight you want.", "Use a club with more loft for the high shot if needed."],
                  diagram: .init(surface: .grass, elements: [.golfer(0.3, 0.85), .ball(0.47, 0.85), .flag(0.47, 0.12), .path([0.47, 0.83, 0.47, 0.16]), .label("same line, 3 heights", 0.68, 0.5), .label("low · mid · high", 0.68, 0.6)])),
    ]

    // MARK: - Chipping

    static let chipping: [GolfDrill] = [
        GolfDrill(id: "hoop-landing", name: "Landing Circle", group: .chipping, focus: [.distance], level: 1, minutes: 15, place: .greenside,
                  equipment: ["Hula hoop, towel or tees", "Wedge"],
                  summary: "Land chips inside a circle and let them roll to the hole.",
                  why: "Chipping is about where the ball lands. A defined circle makes that the target.",
                  steps: ["Put a hoop (or make a 3-foot circle of tees) on the green, about a third of the way to the hole.",
                          "Chip balls to land inside the circle.",
                          "Note how far each rolls out.",
                          "Move the circle and switch clubs to learn different roll-outs."],
                  goal: "6 of 10 landing in the circle.",
                  tips: ["Pick the least-lofted club that still lands on the green.", "Short side? Use the circle closer to the edge."],
                  diagram: .init(surface: .fringeToGreen, elements: [.golfer(0.3, 0.85), .ball(0.47, 0.85), .zone(0.47, 0.5, 0.06), .hole(0.5, 0.12), .path([0.47, 0.83, 0.47, 0.52]), .path([0.47, 0.48, 0.5, 0.15])])),

        GolfDrill(id: "three-club", name: "Three-Club Chip", group: .chipping, focus: [.distance, .trajectory], level: 2, minutes: 15, place: .greenside,
                  equipment: ["8 iron, pitching wedge, sand wedge"],
                  summary: "Same stroke, three clubs: learn how much each one rolls.",
                  why: "Choosing the right club often matters more than technique. Know each club's carry/roll ratio.",
                  steps: ["From one spot off the green, chip 5 balls each with an 8 iron, PW and SW.",
                          "Use the same short, putting-like stroke each time.",
                          "Watch where each club lands and how far it rolls.",
                          "Note the ratios (roughly 1:4, 1:2, 1:1)."],
                  goal: "Know your roll-out for each club well enough to pick one on the course without thinking.",
                  tips: ["Ball back in the stance, weight forward.", "Firm wrists; rock the shoulders."],
                  diagram: .init(surface: .fringeToGreen, elements: [.golfer(0.3, 0.88), .ball(0.47, 0.88), .hole(0.5, 0.1), .zone(0.48, 0.58, 0.03), .zone(0.49, 0.4, 0.03), .zone(0.495, 0.24, 0.03), .path([0.47, 0.86, 0.48, 0.55, 0.5, 0.13]), .label("8i lands", 0.6, 0.58), .label("PW lands", 0.61, 0.4), .label("SW lands", 0.62, 0.24)])),

        GolfDrill(id: "brush-drill", name: "Brush the Line", group: .chipping, focus: [.strike], level: 1, minutes: 10, place: .greenside,
                  equipment: ["Tee or chalk line", "Wedge"],
                  summary: "Brush the grass just in front of a line to fix chunked chips.",
                  why: "Chunked chips come from bottoming out behind the ball. Brushing ahead of a line builds a forward low point.",
                  steps: ["Lay a tee or draw a line on the fringe.",
                          "Without a ball, brush the grass on the target side of the line.",
                          "Place a ball just ahead of the line and repeat the brush.",
                          "Keep weight on your lead foot throughout."],
                  goal: "10 brushes on the target side of the line, then 10 crisp chips.",
                  tips: ["Lean the shaft slightly forward.", "Hear the 'brush', not a 'thud'."],
                  diagram: .init(surface: .fringeToGreen, elements: [.golfer(0.3, 0.8), .line(0.38, 0.82, 0.56, 0.82), .ball(0.47, 0.78), .label("brush ahead", 0.67, 0.74), .path([0.47, 0.76, 0.48, 0.2])])),

        GolfDrill(id: "lead-hand-chip", name: "Lead Hand Chips", group: .chipping, focus: [.strike, .face], level: 2, minutes: 10, place: .greenside,
                  equipment: ["Wedge"],
                  summary: "Chip with only your lead hand to stop the trail hand flipping.",
                  why: "The trail hand takes over in nervous chipping. Lead hand only teaches the club to lead.",
                  steps: ["Grip down and hold the club in your lead hand only.",
                          "Hit short chips, keeping the wrist flat through impact.",
                          "After 10, add the trail hand back lightly.",
                          "Copy the lead-hand feel."],
                  goal: "Solid contact with consistent roll-out from 10 lead-hand chips.",
                  tips: ["Small stroke, about knee to knee.", "Brace the lead arm against your chest."],
                  diagram: .init(surface: .fringeToGreen, elements: [.golfer(0.3, 0.8), .ball(0.47, 0.8), .hole(0.5, 0.15), .label("lead hand only", 0.28, 0.5), .path([0.47, 0.78, 0.5, 0.18])])),

        GolfDrill(id: "arm-connection", name: "Headcover Under the Arm", group: .chipping, focus: [.sequencing], level: 1, minutes: 10, place: .greenside,
                  equipment: ["Headcover or glove", "Wedge"],
                  summary: "Keep a headcover pinned under your lead arm while you chip.",
                  why: "When the arms disconnect, the stroke gets flippy and inconsistent. Staying connected keeps body and arms together.",
                  steps: ["Tuck a headcover under your lead armpit.",
                          "Chip balls while keeping it there.",
                          "Turn your chest to move the club; don't use your hands.",
                          "If it drops, you lifted the arms."],
                  goal: "10 chips with the headcover still in place.",
                  tips: ["Also works for short pitches.", "Feel the club and chest finish together."],
                  diagram: .init(surface: .fringeToGreen, elements: [.golfer(0.3, 0.8), .headcover(0.37, 0.68), .ball(0.47, 0.8), .label("under arm", 0.27, 0.52), .path([0.47, 0.78, 0.5, 0.2])])),

        GolfDrill(id: "par-18", name: "Par 18 Up & Down", group: .chipping, focus: [.pressure], level: 3, minutes: 25, place: .greenside,
                  equipment: ["1 ball", "Wedge + putter"],
                  summary: "Nine chip-and-putt holes, par 2 each. Shoot under 18.",
                  why: "It links chipping and putting under real pressure: one ball, one chance.",
                  steps: ["Choose 9 spots around the green: different lies, lengths and slopes.",
                          "From each, chip and then putt out with one ball.",
                          "Par is 2 for each hole.",
                          "Add up your score for the 9."],
                  goal: "Beat your best score. Under 18 is excellent.",
                  tips: ["Include at least two tough lies.", "Track scores to see your short-game trend."],
                  diagram: .init(surface: .fringeToGreen, elements: [.hole(0.5, 0.3), .ball(0.12, 0.75), .ball(0.3, 0.88), .ball(0.5, 0.9), .ball(0.72, 0.86), .ball(0.88, 0.72), .ball(0.08, 0.45), .ball(0.92, 0.4), .ball(0.2, 0.12), .ball(0.8, 0.1), .label("9 spots", 0.5, 0.65)])),
    ]

    // MARK: - Bunker

    static let bunker: [GolfDrill] = [
        GolfDrill(id: "sand-line", name: "Line in the Sand", group: .bunker, focus: [.strike], level: 1, minutes: 10, place: .bunker,
                  equipment: ["Sand wedge"],
                  summary: "Draw a line and make every splash start on it.",
                  why: "Bunker shots need the club to enter the sand at a consistent spot behind the ball. The line shows where you're entering.",
                  steps: ["Draw a line in the sand perpendicular to your target.",
                          "Without a ball, make swings that enter the sand right on the line.",
                          "Then place a ball 2 inches in front of the line.",
                          "Splash the sand from the line forward, throwing the ball out."],
                  goal: "8 of 10 swings entering on the line.",
                  tips: ["Open the face before you take your grip.", "Keep swinging through to a full finish."],
                  diagram: .init(surface: .bunkerToGreen, elements: [.golfer(0.3, 0.82), .line(0.38, 0.84, 0.58, 0.84), .ball(0.47, 0.79), .flag(0.5, 0.18), .label("enter here", 0.68, 0.86), .path([0.47, 0.77, 0.5, 0.22])])),

        GolfDrill(id: "dollar-bill", name: "Dollar Bill Splash", group: .bunker, focus: [.strike], level: 2, minutes: 10, place: .bunker,
                  equipment: ["Sand wedge"],
                  summary: "Remove a dollar-bill-sized patch of sand with the ball on top.",
                  why: "It teaches how much sand to take: not too deep, not too thin.",
                  steps: ["Draw a rectangle about 6 inches long and 2 inches wide around the ball.",
                          "The ball sits slightly forward of centre in the rectangle.",
                          "Swing so the club removes the whole rectangle of sand.",
                          "Repeat with fresh rectangles."],
                  goal: "Ball out on the green and the whole rectangle gone, 7 of 10 times.",
                  tips: ["Commit through the sand; deceleration is the main fault.", "Check your divot shape after each swing."],
                  diagram: .init(surface: .bunkerToGreen, elements: [.golfer(0.3, 0.82), .line(0.43, 0.75, 0.43, 0.9), .line(0.52, 0.75, 0.52, 0.9), .line(0.43, 0.75, 0.52, 0.75), .line(0.43, 0.9, 0.52, 0.9), .ball(0.475, 0.8), .flag(0.5, 0.18), .path([0.475, 0.78, 0.5, 0.22])])),

        GolfDrill(id: "tee-in-sand", name: "Tee in the Sand", group: .bunker, focus: [.strike], level: 1, minutes: 10, place: .bunker,
                  equipment: ["Tees", "Sand wedge"],
                  summary: "Bury a tee under the ball and splash it out.",
                  why: "It gives a clear target under the ball so you hit the sand at the right depth.",
                  steps: ["Push a tee into the sand until just its top is level with the surface.",
                          "Set a ball on top.",
                          "Swing to knock the tee out of the sand.",
                          "The ball comes out with it on a cushion of sand."],
                  goal: "Tee knocked out with the ball onto the green, 8 of 10.",
                  tips: ["Start without a ball.", "Keep the face open and the swing long."],
                  diagram: .init(surface: .bunkerToGreen, elements: [.golfer(0.3, 0.8), .tee(0.47, 0.8), .ball(0.47, 0.8), .flag(0.5, 0.15), .label("tee under ball", 0.68, 0.82), .path([0.47, 0.78, 0.5, 0.2])])),

        GolfDrill(id: "bunker-ladder", name: "Bunker Ladder", group: .bunker, focus: [.distance], level: 3, minutes: 15, place: .bunker,
                  equipment: ["Sand wedge", "Tees or towels"],
                  summary: "Hit splash shots to three distances by changing swing length.",
                  why: "Most golfers have one bunker shot. Real greenside bunkers need short, medium and long versions.",
                  steps: ["Mark targets on the green at 10, 20 and 30 feet.",
                          "Use the same amount of sand; change only the swing length.",
                          "Hit 3 balls to each target.",
                          "Then alternate targets randomly."],
                  goal: "Finish within 6 feet of each target with most balls.",
                  tips: ["Longer swing = longer shot; don't change how hard you hit.", "Square the face a little for the long ones."],
                  diagram: .init(surface: .bunkerToGreen, elements: [.golfer(0.3, 0.85), .ball(0.47, 0.85), .zone(0.47, 0.48, 0.04), .zone(0.47, 0.33, 0.04), .zone(0.47, 0.16, 0.04), .label("10 ft", 0.58, 0.48), .label("20 ft", 0.58, 0.33), .label("30 ft", 0.58, 0.16)])),
    ]

    // MARK: - Putting

    static let putting: [GolfDrill] = [
        GolfDrill(id: "clock-drill", name: "Clock Drill", group: .putting, focus: [.pressure, .startLine], level: 2, minutes: 10, place: .green,
                  equipment: ["Tees", "Balls"],
                  summary: "Putts from 12 spots around the hole like numbers on a clock.",
                  why: "One of the most common drills on tour. It covers every break from short range under pressure.",
                  steps: ["Put 12 tees in a circle 3–4 feet from a hole.",
                          "Putt from each tee, going around the clock.",
                          "If you miss, start again from 12 o'clock.",
                          "Move to 5 feet once you can do a full circle."],
                  goal: "Make all 12 in a row.",
                  tips: ["Choose a hole on a slope so the break changes.", "Full routine on every putt."],
                  diagram: .init(surface: .green, elements: [.hole(0.5, 0.5), .ring(0.5, 0.5, 0.18), .ball(0.5, 0.1), .label("12", 0.5, 0.03), .label("3", 0.72, 0.5), .label("6", 0.5, 0.97), .label("9", 0.28, 0.5)])),

        GolfDrill(id: "putting-gate", name: "Putting Gate", group: .putting, focus: [.startLine, .face], level: 1, minutes: 10, place: .green,
                  equipment: ["4 tees"],
                  summary: "Roll the ball through a gate just in front of it.",
                  why: "Start line comes mainly from face angle. A narrow gate shows if the face is square at impact.",
                  steps: ["Find a straight 6-foot putt.",
                          "Put two tees just wider than the ball, 12 inches in front of it.",
                          "Add two tees either side of your putter head to keep the stroke centred.",
                          "Roll putts through the gate without touching the tees."],
                  goal: "20 putts through the gate in a row.",
                  tips: ["Narrow the gate as you improve.", "Tour players use this daily."],
                  diagram: .init(surface: .green, elements: [.ball(0.5, 0.82), .tee(0.45, 0.82), .tee(0.55, 0.82), .tee(0.47, 0.62), .tee(0.53, 0.62), .hole(0.5, 0.12), .path([0.5, 0.8, 0.5, 0.16]), .label("gate", 0.62, 0.62)])),

        GolfDrill(id: "lag-ladder", name: "Lag Ladder", group: .putting, focus: [.distance], level: 2, minutes: 15, place: .green,
                  equipment: ["Tees", "Balls"],
                  summary: "Each putt must finish past the last but before the end tee.",
                  why: "Three-putts come from poor speed. This builds feel for small distance changes.",
                  steps: ["Put a tee 10 feet away and another at 30 feet as the 'back wall'.",
                          "Putt the first ball just past the 10-foot tee.",
                          "Each next ball must finish past the previous ball but short of the back wall.",
                          "Count how many balls you fit in."],
                  goal: "Fit 6 or more balls between the tees.",
                  tips: ["Smaller gaps between balls = better speed control.", "Look at the target, not the ball, on practice strokes."],
                  diagram: .init(surface: .green, elements: [.ball(0.5, 0.92), .tee(0.45, 0.7), .tee(0.45, 0.1), .ball(0.53, 0.64), .ball(0.53, 0.54), .ball(0.53, 0.44), .ball(0.53, 0.34), .label("10 ft", 0.36, 0.7), .label("back wall", 0.33, 0.1), .path([0.5, 0.9, 0.53, 0.68])])),

        GolfDrill(id: "circle-drill", name: "3-Foot Circle", group: .putting, focus: [.pressure], level: 3, minutes: 15, place: .green,
                  equipment: ["Tees", "Balls"],
                  summary: "Make a long streak of 3-footers from a circle around the hole.",
                  why: "Short putts decide scores. Building a streak puts you under real pressure.",
                  steps: ["Put tees in a 3-foot circle around a hole.",
                          "Putt from each tee in turn.",
                          "Count consecutive makes.",
                          "A miss resets the count to zero."],
                  goal: "Beat your record streak. Phil Mickelson famously aims for 100 in a row.",
                  tips: ["Pick a firm speed that takes out most of the break.", "Same routine every putt."],
                  diagram: .init(surface: .green, elements: [.hole(0.5, 0.5), .ring(0.5, 0.5, 0.13), .ball(0.63, 0.5), .ball(0.5, 0.29), .ball(0.37, 0.5), .label("3 ft", 0.68, 0.38)])),

        GolfDrill(id: "spot-putt", name: "Spot Putting", group: .putting, focus: [.startLine, .alignment], level: 1, minutes: 10, place: .green,
                  equipment: ["Coin or ball marker"],
                  summary: "Roll the ball over a coin a foot in front of you.",
                  why: "Aiming at a close spot is easier than a hole 20 feet away. It's how many tour players aim.",
                  steps: ["Read the putt and pick your start line.",
                          "Place a coin on that line 12 inches ahead of the ball.",
                          "Aim the putter face at the coin.",
                          "Roll the ball over the coin; the speed and break do the rest."],
                  goal: "Roll over the coin on 9 of 10 putts.",
                  tips: ["On course, pick a discoloured blade of grass instead.", "Combine with the gate drill."],
                  diagram: .init(surface: .green, elements: [.ball(0.45, 0.85), .coin(0.47, 0.68), .hole(0.65, 0.12), .path([0.45, 0.83, 0.47, 0.68, 0.55, 0.35, 0.64, 0.15]), .label("coin", 0.38, 0.68)])),

        GolfDrill(id: "fringe-drill", name: "Fringe Drill", group: .putting, focus: [.distance], level: 1, minutes: 10, place: .green,
                  equipment: ["Balls"],
                  summary: "Putt long distances to stop as close to the fringe as possible.",
                  why: "Taking the hole away removes the pressure to make it and focuses you only on pace.",
                  steps: ["Stand 30–40 feet from the edge of the green.",
                          "Putt balls trying to stop just short of the fringe.",
                          "Anything onto the fringe counts as a miss.",
                          "Change your distance every 3 balls."],
                  goal: "5 of 10 finishing within a putter length of the fringe without touching it.",
                  tips: ["Great pre-round speed calibration.", "Make practice strokes looking at the fringe."],
                  diagram: .init(surface: .green, elements: [.line(0.03, 0.1, 0.97, 0.1), .label("fringe", 0.5, 0.04), .ball(0.45, 0.88), .ball(0.55, 0.88), .path([0.5, 0.85, 0.5, 0.18]), .label("stop just short", 0.68, 0.22)])),

        GolfDrill(id: "eyes-on-hole", name: "Look at the Hole", group: .putting, focus: [.distance, .tempo], level: 2, minutes: 10, place: .green,
                  equipment: ["Balls"],
                  summary: "Putt while looking at the hole instead of the ball.",
                  why: "It switches your brain to the target and smooths out a jabby or tense stroke. Jordan Spieth uses it on short putts.",
                  steps: ["Set up normally, then turn your eyes to the hole.",
                          "Keep looking at it while you make the stroke.",
                          "Start at 6 feet, then try 20 and 30 feet.",
                          "Compare your speed with normal putts."],
                  goal: "Distance control on long putts as good as, or better than, your normal stroke.",
                  tips: ["Trust it: your eyes give your hands the distance.", "Good cure for nerves on short putts."],
                  diagram: .init(surface: .green, elements: [.ball(0.5, 0.85), .hole(0.5, 0.15), .path([0.5, 0.83, 0.5, 0.18]), .label("eyes here", 0.62, 0.12)])),

        GolfDrill(id: "chalk-line", name: "Chalk Line", group: .putting, focus: [.startLine, .alignment], level: 2, minutes: 10, place: .green,
                  equipment: ["Chalk line or string", "Tees"],
                  summary: "Putt along a straight chalk line to see your true aim and stroke.",
                  why: "It shows instantly if you're aimed off or pushing and pulling the stroke.",
                  steps: ["Snap a chalk line (or stretch a string between two tees) from the ball to the hole on a straight putt.",
                          "Set the ball on the line with the logo pointing down it.",
                          "Stroke the ball so it rolls on the line the whole way.",
                          "Start at 4 feet and move back."],
                  goal: "Ball tracking on the line for its whole roll, 8 of 10 from 8 feet.",
                  tips: ["Check your eyes are over the line.", "If it leaves left early, the face is closing."],
                  diagram: .init(surface: .green, elements: [.line(0.5, 0.88, 0.5, 0.15), .tee(0.5, 0.9), .ball(0.5, 0.82), .hole(0.5, 0.12), .label("chalk line", 0.62, 0.5)])),
    ]
}
