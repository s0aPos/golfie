# Golfie

A personal iPhone practice app built around golf drills. It uses SwiftUI, SwiftData, Swift Charts, AVFoundation and Vision, needs iOS 17 or later, and keeps all data on the phone.

The same drill library is published as a static website from `docs/` (GitHub Pages).

## What's in the app
- **Today**: streak, minutes this week, the next session of your program (or a suggested plan), drills ready to level up, shortcuts to the fault finder and a swing check.
- **Drills**: 40 drills, each with a setup diagram, three levels (Easier / Standard / Harder) with their own goals, steps, what good feels like, common mistakes with fixes, tips and when to move on.
  - **Fault finder**: 22 faults → how to tell → likely causes → the drills that fix each cause. Every fault page can build a "Fix" plan.
  - **Plans**: 12 ready-made sessions, your own plans (plan builder), and 4 multi-week programs.
- **Start practice** (centre button): runs a plan block by block with a timer, the goal for your level, result logging and camera checks.
- **Camera**:
  - *Swing check*: live body tracking from a tripod (face-on or down-the-line). It counts swings on its own and checks each one: head sway, hip slide, weight shift, finish balance, tempo, early extension, spine angle, head height.
  - *Record & review*: slow-motion recording (up to 240 fps) or Photos import, frame stepping, ⅒–1× speed, drawing tools (line, angle, circle, freehand), a pose skeleton, address/top/impact jumps, and side-by-side compare.
  - *Putting Lab*: scores the library putting drills (gate, spot, chalk line, eyes on the hole) with stroke analysis.
- **Progress**: weekly minutes, a practice calendar, program progress, per-drill trends, faults worked on, sessions, and the Sim dispersion importer (CSV from Uneekor and others).
- **Settings**: accent colour, backup and restore (one JSON file, format v2; v1 files still load), demo data.

## Project layout
- `Golfie/Resources/`: the drill data (`drills.json`, `faults.json`, `plans.json`, `programs.json`). This is the one source for both the app and the website.
- `Golfie/Drills/`: data model and store, library, drill page, diagrams, logging.
- `Golfie/Practice/`: fault finder, plans, plan builder, programs, the session runner, Today and Progress, practice stats.
- `Golfie/Camera/`: `PoseEngine.swift` (pure swing detection and metrics, unit tested), camera capture and recording, live swing check, clip library, player, drawings and compare.
- `Golfie/Putting/`: the Putting Lab (ported from PuttLab).
- `Golfie/Sim/`: Sim CSV import and dispersion charts.
- `Golfie/Services/Backup.swift`: backup and restore.
- `docs/`: the website (`index.html`, `app.js`, `styles.css`, `data/` copied from Resources).
- `GolfieTests/`: data integrity, pose engine, practice/runner/backup tests; `GolfieTests/Putting/` holds PuttLab's tests.

`project.yml` is the XcodeGen spec. After adding or removing files, run `xcodegen generate`.

## Editing drills
1. Edit the JSON in `Golfie/Resources/`.
2. Run `Tools/sync_site.sh` to copy it into `docs/data/`. A unit test fails if the two don't match.
3. Run the tests: they check that every drill has three levels, mistakes, a feel and a move-on rule, that fault and plan references exist, and that diagrams stay on the canvas.

## Website
The site has the drill library, fault finder and plans, plus a **video studio** (`docs/studio.js`) that runs in the browser:
- The microphone listens for the click of impact (high-pass filter plus a level that adapts to background noise) and keeps 2 s before and 1.5 s after (adjustable). "Save last swing" (or Space) does it by hand. An opened video file gets cut into swings by its sound.
- Lines, angles, circles, boxes, vertical and horizontal guides and freehand drawings sit in one layer shared by the live view and every swing, so they stay in place from swing to swing. You can move, recolour, undo and redo them.
- Review: ⅛–1× speed, frame stepping, a timeline with the sound waveform and an impact marker, instant replay, and a mini live view that keeps recording.
- Compare two swings side by side or overlaid, lined up at impact.
- Clips are JPEG frames held in memory for that tab only. End session (or closing the tab) deletes them; "Save video" downloads one with the drawings burned in.
- The camera needs https (GitHub Pages) or localhost.

Static, no build step. To preview locally:
```
python3 -m http.server 8765 --bind 127.0.0.1 --directory docs
```
Then open http://127.0.0.1:8765. On GitHub, Pages serves `main` → `/docs`.

## Filming tips
Put the phone on a tripod at hip height, 3–4 m away, with your whole body in frame. Face-on: camera square to your chest. Down-the-line: camera behind your hands, pointing at the target.

## Build and run
Open `Golfie.xcodeproj`, choose your iPhone, and run. The free Personal Team signing lasts 7 days; run again from Xcode to renew it. Live camera features need a real phone; in the Simulator, Swing check offers a demo swing.
