# CortiQuiz

[![iOS CI](https://github.com/aashr-n/cortiquiz/actions/workflows/ios.yml/badge.svg)](https://github.com/aashr-n/cortiquiz/actions/workflows/ios.yml)

CortiQuiz is an iOS app for learning human brain anatomy. It is built with SwiftUI and SceneKit on the SPL/PNL/NAC Brain Atlas (2017): 255 labeled structures, grouped into 119 items to learn (a left/right pair counts once).

## Modes

- **Learn**: flashcards, one deck per region. Recall the highlighted structure, reveal it, mark "Got it" or "Study again". Each deck remembers where you left off.
- **3D Quiz**: two formats, switched from the toolbar and remembered.
  - *Name it*: a structure is highlighted in a ghost brain; pick its name from four options.
  - *Find it*: a name is asked and you tap that structure in the 3D brain.
- **MRI Quiz**: identify the highlighted structure on an axial, coronal or sagittal cross-section.
- **3D Atlas**: explore every structure, search by name, explode the brain apart.
- **MRI Slicer**: scroll a cut plane through the brain along any axis.

Learn and both quizzes share one **study region** (all regions, cerebral cortex, subcortical, diencephalon, brainstem, cerebellum, ventricles and white matter) and a **spaced-repetition** schedule: a correct answer is reviewed after a day, then three, then at growing intervals; a miss comes back in ten minutes. The menu's brain lights up what you know, and "Review N due" opens a quiz on what is due.

Structure names are standard anatomical terms (`AnatomyNames.swift` translates the atlas's labels, such as cerebellar lobule codes). Text is set in New York, the system serif.

## Requirements

- Xcode 26.2 or newer
- iOS 26.2 (deployment target; iPhone and iPad)
- Python 3 with numpy, only to regenerate the meshes

There are no package dependencies.

## Build and test

Open `CortiQuizSwift/CortiQuizSwift.xcodeproj` in Xcode and run the `CortiQuizSwift` scheme, or from the command line:

```bash
# unit tests (Swift Testing)
xcodebuild -project CortiQuizSwift/CortiQuizSwift.xcodeproj -scheme CortiQuizSwift \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:CortiQuizSwiftTests test

# UI tests (one smoke test per mode)
xcodebuild -project CortiQuizSwift/CortiQuizSwift.xcodeproj -scheme CortiQuizSwift \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:CortiQuizSwiftUITests test
```

Adjust the simulator name to one you have installed. GitHub Actions (`.github/workflows/ios.yml`) runs the unit tests and compiles the UI tests on every push; `tools/ci_status.sh <sha>` prints a commit's check runs.

## Asset pipeline

The app bundles binary meshes (`CortiQuizSwift/CortiQuizSwift/BrainModels/*.cqmesh`), generated from the atlas's VTK models in `brainAtlas2017-01/models/`:

```bash
python3 tools/build_meshes.py          # regenerate
python3 tools/build_meshes.py --check  # verify the bundled files byte for byte
```

Other tools: `tools/convert_vtk_to_obj.py` exports the atlas as OBJ for other 3D programs, and `tools/icon/make_icon_layers.py` regenerates the app icon's lobe layers. `tools/build_meshes.py` documents the `.cqmesh` format.

## Documentation

- [`plan.md`](plan.md): what the app does, mode by mode.
- [`codenotes.md`](codenotes.md): architecture, files and the history of changes.
- [`todo.md`](todo.md): open items and follow-ups.
- [`docs/plan-real-mri.md`](docs/plan-real-mri.md): plan for real MRI volumes in the MRI modes.
- [`human_atlas_integration_notes.md`](human_atlas_integration_notes.md): notes on adding other atlases.

## Atlas attribution and license

The 3D models and labels come from the SPL/PNL/NAC Brain Atlas (2017), produced by the Surgical Planning Lab and the Psychiatry Neuroimaging Lab at Brigham and Women's Hospital from the MRI of a healthy volunteer. See [`brainAtlas2017-01/README.md`](brainAtlas2017-01/README.md) for the atlas's own description. The atlas is released under the [3D Slicer License](https://github.com/Slicer/Slicer/blob/master/License.txt) (copy in [`brainAtlas2017-01/LICENSE.md`](brainAtlas2017-01/LICENSE.md)); the app's About screen carries the same attribution.
