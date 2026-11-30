# CortiQuiz — To Do

## Binary meshes (2026-11-30) — needs you

1. **Compare the 3D looks with the OBJ build.** The models are now `.cqmesh` files read straight into SceneKit (`MeshLoader.swift`), not OBJs through ModelIO. Vertices and triangles are identical, but the smooth normals and the plain Blinn material are now made by `tools/build_meshes.py` / `MeshFile` rather than by ModelIO, so check the hero brain's outlines, the lit structures in the 3D modes, the x-ray ghost and the MRI cross-sections against a build from before the change.

## Menu redesign (2026-10-15) — needs you

Details in `codenotes.md` → "Menu Redesign".

1. **Feel it on a device.** The simulator can't tell you how the brain flick feels under a real finger (half a turn per screen width, settles in ~3 s; tune `Coordinator.settle`/`fastest` in `HeroBrainView.swift`), or what the clear glass tiles cost next to the 30 fps brain on an older iPhone.
2. **Review and commit.** Nothing from the redesign is committed.

## UI refresh (2026-10-13) — needs you

Details in `codenotes.md` → "UI Refresh".

1. **Try it on a real iPhone and iPad.** Simulators can't tell you how it feels: the hero brain's turn (2M triangles at 30 fps), the x-ray ghost and target pulse, haptics, and the card flip. Check that an older device keeps the hero smooth; if not, lower `HeroSceneView.preferredFramesPerSecond` or hide more deep structures in `HeroBrainModel.load`.
2. **Look over the new app icon** (`CortiQuizSwift/CortiQuizSwift/AppIcon.icon`) in Icon Composer (Xcode → Open Developer Tool). Glass, shadow, and the frontal lobe's pink live in `icon.json`; the lobe shapes come from `python3 tools/icon/make_icon_layers.py`. The old bitmap `AppIcon.appiconset` was removed (it's in git history).
3. **Review and commit.** Nothing from the refresh is committed.

Not done (deliberately), but worth considering for an Apple Design Award submission:
- **App Shortcuts / Siri** ("Start a CortiQuiz quiz") via App Intents, opening a mode through the menu's selection.
- **Localization**: move strings into a String Catalog. The atlas's structure names would need translations too.
- **Light appearance**: the app is dark-only by design (3D stage, MRI conventions). Supporting light mode means light variants of the menu, panels, and icon artwork.
- **App Store screenshots**: the UI tests already capture every screen (`xcrun xcresulttool export attachments`).

---

Follow-ups from the 2026-10-04 code review and fixes (details in `codenotes.md` → "Review Fixes").

## Needs you

1. **Run the tests.** The review fixes build cleanly but the tests have never been run (the run was blocked in that session).
   ```bash
   cd CortiQuizSwift
   xcodebuild -scheme CortiQuizSwift -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
   # unit tests only: add -only-testing:CortiQuizSwiftTests
   ```
   - Watch `SliceClassifierTests/triangleMeshMatchesTheBundledMesh` and `MeshLoaderTests`. MRI Quiz reads triangles from the loaded SceneKit geometry; if those fail, MRI Quiz will show "Couldn't load the brain atlas."
   - The UI tests (one smoke test per mode) have flaked in headless simulators before.

2. **Review and commit.** Nothing from the review fixes is committed.
   - Already staged: untracking `.DS_Store` files and the `xcuserdata` plist, the `OBJMeshParser.swift` → `SliceClassifier.swift` rename, and deleting the UI launch-test template.
   - Everything else is unstaged.
   - `CortiQuizSwift.xcodeproj/xcshareddata/xcodecloud/manifest.json` was created by Xcode during a build. Commit it if you use Xcode Cloud; otherwise ignore it.

## Not done (deliberately)

- **Real MRI volumes for the MRI modes.** The repo already has a label map (`brainAtlas2017-01/volumes/labels/hncma-atlas.nrrd`, 466 KB) and 1 mm T1/T2 scans (`volumes/imaging/A1_grayT1-1mm_resample.nrrd`, 9 MB). Slices now render filled (see `codenotes.md` → "MRI Mode Overhaul"), but slicing the volumes would add a real grayscale MRI underlay, remove the remaining mesh artifacts (faint outlines behind the cut), and turn tap picking and MRI Quiz slice picking into voxel lookups. This is a new feature, not a fix. Plan: [`docs/plan-real-mri.md`](docs/plan-real-mri.md).
- **Git LFS for `brainAtlas2017-01/`** (76 MB in the working tree since the 2026-11-30 trim; 228 MB in history). It only shrinks the clone if history is rewritten and force-pushed.
- **Cerebellar weighting.** Cerebellar lobule pieces are still about 22% of distinct quiz names. If that's too many, down-weight them in `QuizTargetPicker` (`QuizSupport.swift`).

## Other projects

- **Freeway CloudKit setup** (not part of CortiQuiz, which doesn't use CloudKit). Runbook: `~/Documents/freewayApp/CLOUDKIT_RESET.md`
  1. Verify the App IDs and the `iCloud.freewayappContainerOne` container.
  2. Reset the Development environment.
  3. Regenerate the schema from a signed-in device.
  4. Verify sync.
  5. Deploy the schema to Production.
