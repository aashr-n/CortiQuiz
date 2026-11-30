import SwiftUI
import SceneKit

// MARK: - Quiz ViewModel

@MainActor @Observable
final class QuizViewModel {
    var currentTarget: BrainStructure?
    var options: [String] = []
    var correctAnswer: String = ""
    var selectedAnswer: String?
    var showingFeedback = false
    var session = QuizSession()
    var sessionComplete = false
    var scene = SCNScene()
    var isLoading = true
    var loadFailed = false
    var recenterTrigger = false
    private(set) var explodeFactor: Float = 0
    /// What the session asks about; the view persists it (`StudyScope.storageKey`).
    private(set) var scope: StudyScope = .region(.all)

    private var structures: [BrainStructure] = []
    private var structuresByID: [String: BrainStructure] = [:]
    /// Hemisphere pairs share a baseName; targets are picked by name, then by side.
    private var structuresByBaseName: [String: [BrainStructure]] = [:]
    private var names = ScopedNames()
    /// The names this session draws from.
    private var sessionNames: [String] = []
    private var structureNodes: [String: SCNNode] = [:]
    /// Every piece of the current target (same exact name, e.g. a cerebellar lobule's
    /// medial and lateral parts); they highlight as one structure.
    private var targetIDs: Set<String> = []
    private var explodeLayout = ExplodeLayout()
    private var hasLoaded = false

    /// Builds the scene off the main actor. Runs from SwiftUI's `.task`, so leaving the
    /// screen mid-load cancels it and a later visit starts over.
    func load(scope: StudyScope) async {
        guard !hasLoaded else { return }
        self.scope = scope
        let loaded = await Background.run {
            BrainSceneLoader.load { node, _ in
                node.applyStyle(.ghost)
            }
        }
        guard !Task.isCancelled else { return }
        hasLoaded = true
        guard !loaded.structures.isEmpty else {
            loadFailed = true
            isLoading = false
            return
        }

        structures = loaded.structures
        structuresByID = Dictionary(uniqueKeysWithValues: loaded.structures.map { ($0.id, $0) })
        structuresByBaseName = Dictionary(grouping: loaded.structures, by: \.baseName)
        names = ScopedNames(loaded.structures)
        scene = loaded.scene
        structureNodes = loaded.nodes
        explodeLayout = loaded.explodeLayout
        startNewSession()
        isLoading = false
    }

    /// Items in each scope, for the scope menu (the due count changes as you answer).
    var scopeCounts: [StudyScope: Int] { names.counts(store: ProgressStore.shared) }

    /// Switch scope and start over.
    func changeScope(_ newScope: StudyScope) {
        guard newScope != scope else { return }
        scope = newScope
        startNewSession()
    }

    /// A new session in `scope` (all regions if nothing in it is left to ask), as long as
    /// the scope allows without repeats, up to 10 questions.
    func startNewSession() {
        let drawn = names.sessionPool(for: scope, store: ProgressStore.shared)
        scope = drawn.scope
        sessionNames = drawn.names
        session = QuizSession(length: min(10, max(sessionNames.count, 1)))
        sessionComplete = false
        nextQuestion()
    }

    func nextQuestion() {
        guard !session.isFinished else {
            sessionComplete = true
            return
        }
        guard let target = pickTarget() else { return }

        selectedAnswer = nil
        showingFeedback = false
        setExplode(0)
        currentTarget = target
        targetIDs = structures.itemIDs(of: target)
        correctAnswer = target.baseName
        options = QuizOptionBuilder.makeOptions(target: target, pool: structures)
        updateNodeStates()
    }

    private func pickTarget() -> BrainStructure? {
        guard let base = QuizTargetPicker.pick(from: sessionNames, exclude: session.asked) else { return nil }
        session.markAsked(base)
        // A random side, not a random piece, so a side split into several atlas pieces
        // isn't asked more often than its twin.
        guard let members = structuresByBaseName[base],
              let name = Set(members.map(\.name)).randomElement()
        else { return nil }
        return members.first { $0.name == name }
    }

    func answer(_ choice: String) {
        guard !showingFeedback else { return }
        selectedAnswer = choice
        showingFeedback = true

        let correct = choice == correctAnswer
        session.record(correctAnswer: correctAnswer, wasCorrect: correct)
        ProgressStore.shared.record(baseName: correctAnswer, correct: correct, streak: session.streak)
        if correct { Theme.successHaptic() } else { Theme.errorHaptic() }
        updateNodeStates()
    }

    func setExplode(_ factor: Float) {
        explodeFactor = factor
        explodeLayout.apply(factor, to: structureNodes)
    }

    private func updateNodeStates() {
        let targetIDs = self.targetIDs
        let feedback = showingFeedback
        let selected = selectedAnswer
        let selectedIsCorrect = selected == correctAnswer

        // No fade for the first question: the scene isn't on screen yet.
        restyleNodes(structureNodes, duration: isLoading ? 0 : 0.25) { id in
            if targetIDs.contains(id) {
                return .solid(feedback ? SceneColors.correct : SceneColors.target)
            }
            if feedback, let selected, structuresByID[id]?.baseName == selected {
                return .solid(selectedIsCorrect ? SceneColors.pairedCorrect : SceneColors.incorrect)
            }
            return .ghost
        }
        // Draw the eye to a new question's structure; small ones are easy to miss.
        for id in targetIDs {
            guard let node = structureNodes[id] else { continue }
            if feedback { node.stopPulse() } else { node.pulseHighlight() }
        }
    }
}

// MARK: - Quiz View

struct QuizView: View {
    @State private var vm = QuizViewModel()
    /// Shared with Learn and the MRI quiz; the menu's "Review" sets it to `.due`.
    @AppStorage(StudyScope.storageKey) private var storedScope: StudyScope = .region(.all)

    var body: some View {
        ZStack {
            Theme.stage.ignoresSafeArea()

            if vm.isLoading || vm.loadFailed {
                LoadingStateView(message: "Loading quiz…", failed: vm.loadFailed)
            } else {
                StageLayout {
                    ZStack(alignment: .bottom) {
                        SceneKitView(scene: vm.scene, recenterTrigger: vm.recenterTrigger)
                            .accessibilityLabel("3D brain with one structure highlighted in red. Rotate to inspect.")

                        SceneControlsBar(
                            explodeFactor: Binding(get: { vm.explodeFactor }, set: { vm.setExplode($0) }),
                            onRecenter: { vm.recenterTrigger.toggle() }
                        )
                        .padding(12)
                    }
                } panel: {
                    QuizPanel(
                        prompt: "What structure is highlighted?",
                        tip: "Drag to turn the brain, pinch to zoom",
                        session: vm.session,
                        options: vm.options,
                        correctAnswer: vm.correctAnswer,
                        selectedAnswer: vm.selectedAnswer,
                        showingFeedback: vm.showingFeedback,
                        detail: vm.currentTarget?.displayName,
                        onAnswer: { vm.answer($0) },
                        onNext: { vm.nextQuestion() }
                    )
                }
            }
        }
        .navigationSubtitle(vm.isLoading ? "" : QuizSubtitle.text(scope: vm.scope, session: vm.session, showingFeedback: vm.showingFeedback))
        .toolbar {
            if !vm.isLoading && !vm.loadFailed {
                ToolbarItem(placement: .topBarTrailing) {
                    ScopeMenu(
                        scope: Binding(get: { vm.scope }, set: { vm.changeScope($0) }),
                        counts: vm.scopeCounts,
                        includesDue: true
                    )
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ScoreLabel(score: vm.session.score, total: vm.session.answered)
                }
            }
        }
        .onChange(of: vm.scope) { _, scope in storedScope = scope }
        .sessionSummary(isPresented: $vm.sessionComplete) { done in
            QuizResultsView(
                score: vm.session.score,
                total: vm.session.answered,
                bestStreak: vm.session.bestStreak,
                missed: vm.session.missed,
                onPlayAgain: { vm.startNewSession() },
                onDone: done
            )
        }
        .task {
            await vm.load(scope: storedScope)
            // Loading falls back to every region when the saved scope has nothing to ask.
            if !vm.isLoading, storedScope != vm.scope { storedScope = vm.scope }
        }
    }
}
