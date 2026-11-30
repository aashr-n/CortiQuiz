Brain Anatomy Game
A study tool built to help users memorize the anatomy of the human brain through interactive 3D exploration and quizzing. It's powered by the SPL/PNL/NAC Brain Atlas (2017), an open-source dataset containing hundreds of individually labeled brain structures as 3D models, along with MRI volume data.

Main Menu
The app opens to a single menu screen with five modes as Liquid Glass tiles: Learn Mode across the top, then Normal Mode (3D Quiz) and MRI Quiz, then Explore Mode (3D Atlas) and MRI Mode (Slicer), so 3D modes sit on the left and MRI modes on the right. Above them, the atlas brain turns slowly, every gyrus outlined in a soft glow; structures you've answered in quizzes light up on it (gold once mastered), so it doubles as a map of what you know, and you can spin it with a sideways drag. Between the brain and the tiles, lifetime stats (accuracy, structures learning and mastered, structures due for review) once you've started, or a short welcome on first launch, when the Learn tile is marked as the place to start. While structures are due, a prominent "Review N due" button opens the 3D quiz on just those. On iPad landscape the brain sits beside the tiles.

Learn Mode — Flashcards
A no-pressure study deck, one per region of the brain (all regions, cerebral cortex, subcortical, diencephalon, brainstem, cerebellum, ventricles and white matter). One structure (both hemispheres for left/right pairs) is highlighted in the ghost brain; you try to recall it, reveal the name and its place in the hierarchy, then mark it "Got it" or "Study again". Flagged cards come first, then those due for review, then ones you've never studied. "Got it" schedules a new card for review tomorrow; "Study again" cards are re-queued and also flagged so the next quiz asks them first. Each deck remembers where you left off.

Normal Mode — 3D Quiz
The core study mode. The app picks a brain structure by name (a left/right pair counts once, and nothing repeats within a session) from the region you chose, asking structures flagged in Learn Mode first, then those due for review (most overdue first), then ones you've never seen, renders it highlighted in red within a transparent ghost of the full brain (so you can see where it sits anatomically), and asks you to identify it from four multiple-choice options.

The 3D view is fully interactive — you can rotate, zoom, and pan around the brain.
The camera auto-centers on the target structure each round.
Left/right hemisphere equivalents are treated as the same answer (e.g., picking "left putamen" when the answer is "right putamen" still counts).
Options that have both left and right versions are merged into a single choice (e.g., "putamen (left/right)").
After answering, you see immediate green/red feedback and the correct answer if wrong.
A running score is tracked in the top bar.
The 3D Quiz has a second format, "Find it", picked from the toolbar (the choice is remembered): it names a structure ("Find the putamen") and you tap it in the 3D brain. Either hemisphere counts and the first tap is final; a wrong tap turns red and the answer turns green and pulses. Structures outside the chosen region are faint ghosts that taps pass through, and "Show me" gives up on a question. The menu's "Review N due" always opens the Name it format.
Explore Mode — Free Exploration
A sandbox for browsing the entire brain. Every structure from the atlas is loaded into one interactive 3D scene.

Tap any structure to select it. It highlights in green; everything else fades to transparent grey.
An info card at the bottom shows the selected structure's name and its full hierarchical path through the brain's anatomy (e.g., "Brain → Cerebrum → Frontal Lobe → left superior frontal gyrus").
A search bar lets you find structures by name — results filter in real-time as you type, and selecting one highlights it in the 3D view.
An explode view slider spreads all structures outward from their natural positions, letting you peer into the interior of the brain.
A focus button recenters the camera on your selected structure, or resets to the full brain view.
MRI Mode — Dynamic Slicer
A simulated MRI experience using 3D models. The left and right white matter hemispheres are loaded, and a clipping plane slices through them. A slice is taken through the brain, allowing for a mock mri to be visualized (allowing users to see different brain regions within that slice)

A slider moves the slice position from bottom to top of the brain.
As you drag, the model is dynamically cut away in real-time, revealing cross-sectional views similar to scrolling through axial MRI slices — but in a fully rotatable 3D space.
An axis picker switches between axial, coronal, and sagittal planes.

MRI Quiz — Identify From Slices
Generates a cross-section through the brain (axial, coronal, or sagittal) with one structure highlighted and pulsing, and asks you to identify it from four options. Only slices where the target is meaningfully visible (at least ~10 pt across on screen) are used, distractors favor anatomically related structures, and a mini-brain shows where the slice sits.

Both quiz modes run in sessions of 10 questions (fewer when the chosen region or the due list is smaller) that end on a results screen (score, accuracy, the session's best streak, and the structures you missed), and they persist lifetime progress across launches.

Study Scope & Spaced Repetition
Learn and both quizzes share one study scope, picked from a menu in the toolbar: a region of the brain, or (quizzes) "Due now". Every answer schedules the structure's next review: a day, then three, then longer each time it's right; a miss brings it back in ten minutes. A structure is mastered once it's known at a week's interval, and fades back to learning if neglected, so the menu's brain shows what you still know.

Data & Assets
The brain atlas data includes a hierarchical JSON file that defines every structure's name, type, group membership, and associated 3D model file. The app loads this at startup and uses it to drive all modes.

Design
The app should be simple and intuitive. Worthy of an apple design award.

Accessibility
Text uses New York (the system serif) and scales with Dynamic Type. Reduce Motion is respected. Find it is a visual task: its 3D view allows direct touch for VoiceOver users and offers a "Show answer" action, so a stray double-tap never counts as an answer.

Quality
Unit tests (Swift Testing) cover names, regions, the scheduler, progress migration, mesh loading and Find it; GitHub Actions runs them on every push.

