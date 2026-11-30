# CortiQuiz — To Do

Details of what changed live in `codenotes.md`. Nothing here blocks the build: CI is green on the unit tests and compiles the UI tests.

## Needs you: device testing

The simulator can't answer these. Try on a real iPhone (ideally an older one) and an iPad:

- [ ] **Binary meshes**: compare the look with a build from before `ca64121` (OBJ era). Check the hero brain's outlines, lit structures in the 3D modes, the x-ray ghost and the MRI cross-sections. The smooth normals and plain Blinn material now come from `tools/build_meshes.py` / `MeshFile`, not ModelIO.
- [ ] **Hero brain feel**: the flick (half a turn per screen width, settles in about 3 s; tune `Coordinator.settle`/`fastest` in `HeroBrainView.swift`) and whether 2M triangles at 30 fps stays smooth. If not, lower `HeroSceneView.preferredFramesPerSecond` or hide more deep structures in `HeroBrainModel.load`. Also what the clear glass tiles cost next to it.
- [ ] **Find it**: taps land on thin structures (sulci, nerves, small nuclei); wrong/right feedback and the pulse; the scope menu with a small region; "Show me".
- [ ] **VoiceOver in Find it**: a double-tap on the scene must not answer by itself (`.allowsDirectInteraction`); the "Show answer" action works.
- [ ] **Study regions and review schedule**: switch regions in Learn and both quizzes; a Learn deck resumes after leaving the app; "Review N due" appears and opens the quiz on due items; Reset Progress clears the schedule and decks.
- [ ] **Progress migration**: install over a build that has saved progress (version 1) and confirm stats and the review queue survive the renames.
- [ ] **New York typography** at the largest Dynamic Type sizes, on iPhone and iPad; navigation titles and subtitles.
- [ ] **Appearance**: System/Light/Dark in About, including the 3D stage and the MRI modes.
- [ ] Haptics, Reduce Motion, the Learn card flip.
- [ ] Look over the app icon (`AppIcon.icon`) in Icon Composer. Glass, shadow and the frontal lobe's pink live in `icon.json`; the lobe shapes come from `python3 tools/icon/make_icon_layers.py`.

## Memory profiling (open question)

Profile with Instruments (Allocations, Metal System Trace, Memory Graph) on the oldest, lowest-RAM iPhone you support, in Explore (all 255 structures) and in the 3D quizzes.

- Each mode's `SCNView` clones the cached nodes, and the clones share vertex data through `SCNGeometry.copy`. Is it shared on the GPU too, or duplicated per `SCNView`? Not measured. The menu's hero brain, a mode's scene and the MRI mini-brain can be alive at once.
- The `.cqmesh` files are memory-mapped (40 MB); check resident versus dirty memory.
- If it is too heavy: drop the hero brain's scene while a mode is open, decimate far structures, or reuse one `SCNScene` for mini-brains.

## Features not done

- **Real MRI volumes for the MRI modes.** Plan: [`docs/plan-real-mri.md`](docs/plan-real-mri.md).
- **App Shortcuts / Siri** ("Start a CortiQuiz quiz") via App Intents.
- **Localization**: a String Catalog. Structure names would need translations too.
- **App Store screenshots**: the UI tests already capture every screen (`xcrun xcresulttool export attachments`).
- **Cerebellar weighting**: cerebellar items are 18 of 119 (about 15%). If that's too many in the "All regions" quiz, down-weight them in `QuizTargetPicker` (`QuizSupport.swift`).

## Repository size (optional, not done)

`brainAtlas2017-01/` is 76 MB in the working tree but about 228 MB in history, and `.git` stays large because of it. Shrinking it means rewriting history (`git filter-repo` to drop the removed volumes, web viewer and OBJs, or moving the atlas to Git LFS) and force-pushing, which breaks every existing clone. Do it only with a backup and when nobody else has clones.
