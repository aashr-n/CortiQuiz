# CortiQuiz

An iOS app for learning human brain anatomy, built with SwiftUI and SceneKit on the SPL/PNL/NAC Brain Atlas (2017). It has five modes: Learn (flashcards), 3D Quiz (Name it / Find it), MRI Quiz, 3D Atlas and MRI Slicer. Learn and the quizzes share study regions and a spaced-repetition review schedule.

- [`plan.md`](plan.md): what the app does, mode by mode.
- [`codenotes.md`](codenotes.md): architecture, files and the history of changes.
- [`todo.md`](todo.md): open items and follow-ups.
- [`docs/plan-real-mri.md`](docs/plan-real-mri.md): the plan for real MRI volumes in the MRI modes.

## Build

Open `CortiQuizSwift/CortiQuizSwift.xcodeproj` in Xcode 26 (iOS 26.2 deployment target). Unit tests:

```bash
xcodebuild -project CortiQuizSwift/CortiQuizSwift.xcodeproj -scheme CortiQuizSwift \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:CortiQuizSwiftTests test
```

CI (`.github/workflows/ios.yml`) runs the unit tests and builds the UI tests on every push; `tools/ci_status.sh <sha>` prints a commit's check runs.

The brain meshes in `CortiQuizSwift/CortiQuizSwift/BrainModels/` are generated from the atlas by `tools/build_meshes.py` (`--check` verifies them).
