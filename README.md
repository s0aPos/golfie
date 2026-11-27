# Golfie

A personal iPhone app for logging golf rounds shot by shot and tracking strokes gained. It uses SwiftUI, SwiftData and Swift Charts, needs iOS 17 or later, and keeps all data on the phone.

## Project layout
- `Golfie/Design/Neumorphism.swift`: dark neumorphic styling (raised and inset surfaces, buttons, chips, tiles)
- `Golfie/Models/Models.swift`: data models (`Course`, `Round`, `Shot`, `Club`) plus `ShotData`, a plain value type the stats code works on
- `Golfie/Engine/`: expected-strokes tables, strokes-gained maths, round stats (FIR, GIR, scrambling, up-and-downs) and the insight rules
- `Golfie/Features/`: the screens (Home, Rounds, Round entry, Stats, Courses, Course search, Settings)
- `Golfie/Services/`: the GolfCourseAPI client and the demo-data generator
- `Golfie/Putting/`: the Putting Lab, ported from PuttLab and restyled. Open it from the Practice tab; it runs full-screen in landscape.
  - `Core/`: stroke tracking and analysis, the 28 drills, the metronome and settings
  - `Camera/`: camera capture and auto-capture of each stroke
  - `Views/`: the Capture, Drills, History, Setup and Result screens
- `GolfieTests/`: unit tests for the engine; `GolfieTests/Putting/` holds PuttLab's tests

`project.yml` is the XcodeGen spec. After adding or removing files, run `xcodegen generate` to regenerate `Golfie.xcodeproj`.

## GolfCourseAPI setup (course search)
1. Create an account at https://golfcourseapi.com and generate an API key.
2. Open `Config/Secrets.xcconfig`. Git ignores this file. Set:
   ```
   GOLF_COURSE_API_KEY = your_key_here
   ```
3. Rebuild. Courses → **Import from search** now works. Each course is fetched once and saved on the phone.

If you have no key, you can still add courses by hand. **Not yet verified against the live API:** the auth header (`Authorization: Key …`) and the response fields. They are written from the API's public docs as best understood. If the API returns errors, the app shows them.

## Editing a round
Open any finished round and tap the pencil. You can change:
- the course name, date, notes and Finished status (switch it off to keep logging from Home)
- each hole's par and yardage
- every shot: club, result, distance left, penalty, miss direction, holed

You can also insert or delete shots by pressing and holding a shot.

A shot's starting position is never typed in. It always comes from the previous shot's finish, or the tee yardage for the first shot, so later shots update automatically.

Marking a shot holed removes the shots after it. Holes that aren't finished, or have a missing distance, are flagged. Score and strokes gained update live, with the before value shown alongside. Nothing is saved until you tap Save, and Cancel asks before throwing changes away. The code is in `Golfie/Engine/RoundDraft.swift` and `Golfie/Features/RoundEditView.swift`.

## Backup and restore
In Settings → Backup:
- **Back up to Files** writes `Golfie-Backup-YYYY-MM-DD.json`. Save it to iCloud Drive so it survives losing the phone.
- **Restore from backup** replaces all data with the file's contents, after a confirmation.

A backup includes rounds and shots, courses, your bag, sim sessions, putting stroke analyses, putting setup and drill progress, saved drills, the accent colour and the strokes-gained baseline. Putting videos are not included.

The card warns you if your last backup is more than 14 days old. The code is in `Golfie/Services/Backup.swift`.

## Run on your iPhone (free Apple ID)
1. Open `Golfie.xcodeproj` in Xcode.
2. Select the Golfie target → Signing & Capabilities. Pick your Personal Team and change the bundle ID if Xcode asks.
3. Plug in your iPhone, select it as the run destination, and press ⌘R.
4. On the phone, go to Settings → General → VPN & Device Management and trust your developer certificate.
5. With a free Apple ID the install **expires after 7 days**. Run it from Xcode again to renew it. Your data stays on the phone.

## How strokes gained is calculated
For each shot: SG = E(start) − E(end) − 1 − penalty strokes, where E is the expected number of strokes to hole out from that lie and distance. The tour curves are approximations, not official ShotLink data. The handicap baseline scales those curves up so you're compared with a typical player at that handicap.

Shots are sorted into categories as follows:
- Tee shot on a par 4 or 5: off the tee
- Any shot from the green: putting
- Off the green and within 30 yd: around the green
- Everything else: approach

## Putting Lab
Go to Practice → Putting Lab. The screen turns landscape. Hold the phone over the mat with the camera pointing straight down, then do the one-time calibration in Setup: mat corners first, then tap each sticker colour.

Strokes are captured automatically and analysed on the phone. Putting data is separate from round data: settings live in UserDefaults and strokes in `Documents/putting-strokes.json`, with videos in `Documents/Clips/`. Golfie supports a single player only; PuttLab's profiles were removed.

## Sim Dispersion
Go to Practice → Sim Dispersion → Import CSV.
1. Export your session as CSV from Foresight (FSX), Uneekor (View/Refine) or SkyTrak.
2. Put the file in Files. The easiest route is AirDrop → Save to Files → On My iPhone → Golfie, or drag it in with Finder's iPhone file sharing.

The importer (`Golfie/Sim/SimCSV.swift`):
- finds the header row by column names, so title lines above it are fine
- skips a units row and Average / Std Dev rows
- reads offline values written as `-4.2`, `4.2 L` or `R 8`
- handles metres, semicolons and decimal commas
- normalises club names such as `7i`, `DR`, `4H` and `56°`

If a column isn't found, choose it on the import screen. If your left and right come out mirrored, turn on **Swap left / right**.

For each club you get:
- a scatter plot with a 68% core ellipse and a 95% ellipse (drawn once a club has 5 or more shots)
- carry, total, bias, 95% width and depth
- a per-session trend
- a table comparing all clubs

Mishits (carry below 75% of the club's median) are hidden by default; you can turn that off.

## Drills Library
Go to Practice → Drills Library. It has 40 widely used coaching drills:

| Category | Drills |
|---|---|
| Driver | 5 |
| Irons | 11 |
| Wedges | 6 |
| Chipping | 6 |
| Bunker | 4 |
| Putting | 8 |

Each drill is tagged with what it trains (path, strike, face, tempo, sequencing, rotation, alignment, distance control, trajectory, start line, pressure). You can filter by category or focus, search by name or equipment, and star drills to save them.

Each drill page has a top-down setup diagram, its level, time and location, the equipment you need, why it works, numbered steps, a goal and tips. The diagrams are stored as data in `Golfie/Drills/GolfDrillCatalog.swift` and drawn by `DrillDiagramView`. The target is at the top and a right-handed golfer stands to the left of the ball. These putting drills need no camera; the camera-scored putting drills live in the Putting Lab.

## Tracking drills
On any drill's page, tap **+** in the top bar (or **Log a session** further down) to record a session: the result, minutes, date and notes.

Each drill is scored the way it's played (`DrillScoring` in `Golfie/Drills/DrillTracking.swift`):
- **Made / attempts** for most drills, e.g. 8 of 10, or 9 of 14 for Fairway Finder. You pick the number with one tap.
- **A score** for Par 18 (strokes, lower is better), the 3-foot circle and putting gate (longest run in a row), Lag Ladder (balls fitted) and Wedge Ladder (shots before a reset).
- **Done** for routine drills with nothing to count: Wedge Clock, Alignment Station, Stick Across Chest, Three-Club Chip, Look at the Hole.

What you'll see:
- **On each drill page:** your last result, your best (with a trophy), a trend chart, and your recent sessions. Tap a session to edit or delete it.
- **In the library:** this week's sessions and minutes, your practice-day streak, and each drill's last result.
- **On Home and Stats:** drill suggestions show when you last practised each drill.

Drill sessions are included in backups.

## Drill suggestions
The biggest-leak and worst-approach-range insights on Home and Stats each suggest up to 3 library drills, with a reason. The rules live in `Golfie/Engine/DrillSuggestions.swift`:

| Leak | How it decides | Drills it suggests |
|---|---|---|
| Off the tee | 10%+ penalty rate | Fairway Finder |
| Off the tee | mostly right misses | path drills |
| Off the tee | mostly left misses | sequencing / posture drills |
| Off the tee | misses both ways | strike and balance drills |
| Approach | your worst distance range | wedge distance control, iron strike, or long-iron low point |
| Around the green | bunker losses bigger than chip losses | bunker drills; otherwise chipping drills |
| Putting | worst of short (≤ 8 ft), mid (8–20 ft) or lag (> 20 ft) | short-putt pressure, start-line, or speed drills |

No drill is suggested twice across the cards.

## Roadmap
- v1.1: GPS shot positions and distance to the green
- Custom drills and drill score logging
