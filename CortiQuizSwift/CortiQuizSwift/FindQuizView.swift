import SwiftUI
import SceneKit

// MARK: - Pure Logic

/// How one structure is painted in the Find quiz.
nonisolated enum FindPaint: Equatable {
    /// Out of scope: x-ray, and not tappable.
    case ghost
    /// In scope: solid in its atlas color.
    case atlas
    /// The structure that was asked for, once answered.
    case correct
    /// The wrong structure that was tapped.
    case incorrect
}

/// Decisions of the Find quiz that don't need a scene, kept apart so they can be tested.
nonisolated enum FindQuizLogic {
    /// The first of `hitIDs` (nearest first) that is in scope. Out-of-scope structures are
    /// ghosts, so a tap passes through them to whatever is behind.
    static func firstInScope(_ hitIDs: [String], inScope: Set<String>) -> String? {
        hitIDs.first { inScope.contains($0) }
    }

    /// Either hemisphere of the asked-for structure counts, so items compare by `baseName`.
    static func isCorrect(tappedBaseName: String, target: String) -> Bool {
        tappedBaseName == target
    }

    /// "Find the putamen". Names are lowercase in the atlas, which reads right mid-sentence.
    static func prompt(for baseName: String) -> String {
        "Find the \(baseName)"
    }

    static func paint(
        inScope: Bool,
        isTarget: Bool,
        isTapped: Bool,
        answered: Bool
    ) -> FindPaint {
        if answered {
            if isTarget { return .correct }
            if isTapped { return .incorrect }
        }
        return inScope ? .atlas : .ghost
    }
}

/// Which structures a Find session asks about. `baseNames` nil means every structure.
nonisolated struct FindScope: Equatable, Sendable {
    var baseNames: Set<String>?

    static let all = FindScope(baseNames: nil)
    var isAll: Bool { baseNames == nil }

    func contains(_ baseName: String) -> Bool {
        baseNames?.contains(baseName) ?? true
    }
}

// MARK: - ViewModel

@MainActor @Observable
final class FindQuizViewModel {
    enum Outcome: Equatable {
        case correct
        /// Tapped the wrong structure (its display name).
        case wrong(tapped: String)
        /// Gave up ("Show me", or the VoiceOver action).
        case skipped
    }

    var scene = SCNScene()
    var isLoading = true
    var loadFailed = false
    var recenterTrigger = false
    var session = QuizSession()
    var sessionComplete = false
    private(set) var explodeFactor: Float = 0
    private(set) var targetBaseName = ""
    private(set) var outcome: Outcome?
    /// The structures this session asks about (solid and tappable; the rest are ghosts).
    private(set) var scope: FindScope
    /// The study region `scope` comes from (`.all` when built with an explicit scope).
    private(set) var region: StudyRegion = .all

    var showingFeedback: Bool { outcome != nil }
    var prompt: String { FindQuizLogic.prompt(for: targetBaseName) }

    private var structures: [BrainStructure] = []
    private var structuresByID: [String: BrainStructure] = [:]
    private var structureNodes: [String: SCNNode] = [:]
    private var inScopeIDs: Set<String> = []
    private var scopeBaseNames: [String] = []
    /// Item names per region, for the scope menu and region changes.
    private var regionNames: [StudyRegion: Set<String>] = [:]
    private var targetIDs: Set<String> = []
    private var tappedIDs: Set<String> = []
    private var explodeLayout = ExplodeLayout()
    private var hasLoaded = false

    init(scope: FindScope = .all) {
        self.scope = scope
    }

    /// Load with `region` deciding the scope (`.all`: the scope given at init).
    func load(region: StudyRegion = .all) async {
        guard !hasLoaded else { return }
        self.region = region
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
        scene = loaded.scene
        structureNodes = loaded.nodes
        explodeLayout = loaded.explodeLayout

        var names: [StudyRegion: Set<String>] = [:]
        for s in loaded.structures {
            names[.all, default: []].insert(s.baseName)
            if let home = StudyRegion.region(of: s) { names[home, default: []].insert(s.baseName) }
        }
        regionNames = names
        if region != .all { scope = FindScope(baseNames: names[region] ?? []) }

        applyScope()
        guard !scopeBaseNames.isEmpty else {
            loadFailed = true
            isLoading = false
            return
        }
        startNewSession()
        isLoading = false
    }

    /// Items in each region, for the scope menu.
    var scopeCounts: [StudyScope: Int] {
        var counts: [StudyScope: Int] = [:]
        for region in StudyRegion.allCases { counts[.region(region)] = regionNames[region]?.count ?? 0 }
        return counts
    }

    /// Study another region: its structures become the solid, tappable ones, and the
    /// session starts over.
    func changeRegion(_ newRegion: StudyRegion) {
        guard newRegion != region, !isLoading,
              let names = regionNames[newRegion], !names.isEmpty else { return }
        region = newRegion
        scope = newRegion == .all ? .all : FindScope(baseNames: names)
        applyScope()
        startNewSession()
    }

    private func applyScope() {
        let scoped = structures.filter { scope.contains($0.baseName) }
        inScopeIDs = Set(scoped.map(\.id))
        scopeBaseNames = Set(scoped.map(\.baseName)).sorted()
    }

    func startNewSession() {
        session = QuizSession(length: min(10, max(scopeBaseNames.count, 1)))
        sessionComplete = false
        nextQuestion()
    }

    func nextQuestion() {
        guard !session.isFinished else {
            sessionComplete = true
            return
        }
        guard let base = QuizTargetPicker.pick(from: scopeBaseNames, exclude: session.asked) else { return }

        for id in targetIDs { structureNodes[id]?.stopPulse() }
        session.markAsked(base)
        targetBaseName = base
        targetIDs = Set(structures.filter { $0.baseName == base }.map(\.id))
        tappedIDs = []
        outcome = nil
        setExplode(0)
        updateNodeStates()
    }

    /// Hits arrive nearest-first. Only in-scope structures can be picked.
    func handleTap(_ hits: [SCNHitTestResult]) {
        guard !isLoading, outcome == nil else { return }
        let ids = hits.compactMap { structureID(for: $0.node) }
        guard let id = FindQuizLogic.firstInScope(ids, inScope: inScopeIDs),
              let tapped = structuresByID[id] else { return }

        if FindQuizLogic.isCorrect(tappedBaseName: tapped.baseName, target: targetBaseName) {
            finish(.correct)
        } else {
            tappedIDs = structures.itemIDs(of: tapped)
            finish(.wrong(tapped: tapped.displayName))
        }
    }

    /// Give up on this question: it counts as missed and the answer is shown.
    func skip() {
        guard !isLoading, outcome == nil else { return }
        finish(.skipped)
    }

    private func finish(_ result: Outcome) {
        outcome = result
        let correct = result == .correct
        session.record(correctAnswer: targetBaseName, wasCorrect: correct)
        ProgressStore.shared.record(baseName: targetBaseName, correct: correct, streak: session.streak)
        if correct { Theme.successHaptic() } else { Theme.errorHaptic() }
        updateNodeStates()
        if !correct {
            for id in targetIDs { structureNodes[id]?.pulseHighlight() }
        }
    }

    func setExplode(_ factor: Float) {
        explodeFactor = factor
        explodeLayout.apply(factor, to: structureNodes)
    }

    private func updateNodeStates() {
        let answered = showingFeedback
        restyleNodes(structureNodes, duration: isLoading ? 0 : 0.25) { id in
            let paint = FindQuizLogic.paint(
                inScope: inScopeIDs.contains(id),
                isTarget: targetIDs.contains(id),
                isTapped: tappedIDs.contains(id),
                answered: answered
            )
            switch paint {
            case .ghost: return .ghost
            case .atlas: return .solid(structuresByID[id].map { UIColor($0.color) } ?? SceneColors.ghost)
            case .correct: return .solid(SceneColors.correct)
            case .incorrect: return .solid(SceneColors.incorrect)
            }
        }
    }

    /// The structure a hit belongs to (the hit node may be a child of the structure node).
    private func structureID(for node: SCNNode) -> String? {
        var current: SCNNode? = node
        while let n = current {
            if let name = n.name, structureNodes[name] != nil { return name }
            current = n.parent
        }
        return nil
    }
}

// MARK: - View

/// "Find it": given a name, tap that structure in the 3D brain.
struct FindQuizView: View {
    @State private var vm: FindQuizViewModel
    /// Shared with Learn and the other quizzes. Find studies regions; "Due now" reads as
    /// every region (due structures still come first).
    @AppStorage(StudyScope.storageKey) private var storedScope: StudyScope = .region(.all)

    init(scope: FindScope = .all) {
        _vm = State(initialValue: FindQuizViewModel(scope: scope))
    }

    var body: some View {
        ZStack {
            Theme.stage.ignoresSafeArea()

            if vm.isLoading || vm.loadFailed {
                LoadingStateView(message: "Loading quiz…", failed: vm.loadFailed)
            } else {
                StageLayout {
                    ZStack(alignment: .bottom) {
                        SceneKitView(scene: vm.scene, onTap: { hits in
                            vm.handleTap(hits)
                        }, recenterTrigger: vm.recenterTrigger)
                        .accessibilityLabel("3D brain. \(vm.prompt). Tap the structure, or use the Show answer action.")
                        // Without direct interaction, a VoiceOver double-tap sends a synthetic tap
                        // at the view's center and would record a miss by accident.
                        .accessibilityAddTraits(.allowsDirectInteraction)
                        .accessibilityAction(named: "Show answer") { vm.skip() }

                        SceneControlsBar(
                            explodeFactor: Binding(get: { vm.explodeFactor }, set: { vm.setExplode($0) }),
                            onRecenter: { vm.recenterTrigger.toggle() }
                        )
                        .padding(12)
                    }
                } panel: {
                    FindQuizPanel(
                        prompt: vm.prompt,
                        scopeIsAll: vm.scope.isAll,
                        session: vm.session,
                        targetName: vm.targetBaseName.sentenceCased,
                        outcome: vm.outcome,
                        onSkip: { vm.skip() },
                        onNext: { vm.nextQuestion() }
                    )
                }
            }
        }
        .navigationSubtitle(vm.isLoading ? "" : QuizSubtitle.text(scope: .region(vm.region), session: vm.session, showingFeedback: vm.showingFeedback))
        .toolbar {
            if !vm.isLoading && !vm.loadFailed {
                ToolbarItem(placement: .topBarTrailing) {
                    ScopeMenu(
                        scope: Binding(get: { .region(vm.region) }, set: { if let region = $0.region { vm.changeRegion(region) } }),
                        counts: vm.scopeCounts
                    )
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ScoreLabel(score: vm.session.score, total: vm.session.answered)
                }
            }
        }
        .onChange(of: vm.region) { _, region in storedScope = .region(region) }
        .sessionSummary(isPresented: $vm.sessionComplete) { done in
            QuizResultsView(
                score: vm.session.score,
                total: vm.session.answered,
                bestStreak: vm.session.bestStreak,
                missed: vm.session.missed,
                verb: "found",
                onPlayAgain: { vm.startNewSession() },
                onDone: done
            )
        }
        .task { await vm.load(region: vm.scope.isAll ? storedScope.region ?? .all : .all) }
    }
}

/// `QuizPanel` without answer options: progress, the prompt (the verdict once answered), and
/// an action row that holds the tip and a Show me button until Next replaces it.
struct FindQuizPanel: View {
    let prompt: String
    let scopeIsAll: Bool
    let session: QuizSession
    let targetName: String
    let outcome: FindQuizViewModel.Outcome?
    let onSkip: () -> Void
    let onNext: () -> Void

    @ScaledMetric(relativeTo: .headline) private var headerHeight: CGFloat = 70
    @ScaledMetric(relativeTo: .headline) private var actionHeight: CGFloat = 84

    var body: some View {
        VStack(spacing: 14) {
            SessionProgressBar(results: session.results, total: session.length)
                .padding(.horizontal, 2)

            Group {
                if let outcome {
                    verdict(outcome)
                } else {
                    Text(prompt)
                        .font(Theme.headingFont)
                        .multilineTextAlignment(.center)
                }
            }
            .transition(.blurReplace)
            .frame(minHeight: headerHeight)

            Group {
                if outcome != nil {
                    nextButton
                        .transition(.scale(0.92).combined(with: .opacity))
                } else {
                    VStack(spacing: 8) {
                        Label(scopeIsAll
                              ? "Tap it in the brain. Deep structures hide inside: drag the explode slider."
                              : "Tap it in the brain. Faint structures are out of scope.",
                              systemImage: "hand.tap")
                            .font(Theme.font(.footnote))
                            .foregroundStyle(Theme.textTertiary)
                            .multilineTextAlignment(.center)
                        Button("Show me", action: onSkip)
                            .buttonStyle(.glass)
                            .accessibilityHint("Gives up on this question and shows the answer")
                    }
                    .transition(.opacity)
                }
            }
            .frame(minHeight: actionHeight)
        }
        .animation(.snappy, value: outcome)
    }

    private func verdict(_ outcome: FindQuizViewModel.Outcome) -> some View {
        let correct = outcome == .correct
        return VStack(spacing: 3) {
            HStack(spacing: 8) {
                Label(correct ? "Correct" : "Not quite",
                      systemImage: correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(Theme.headingFont)
                    .foregroundStyle(correct ? Theme.correct : Theme.incorrect)
                    .symbolEffect(.bounce, value: outcome)
                if correct, session.streak >= 3 {
                    Label("\(session.streak) in a row", systemImage: "flame.fill")
                        .font(Theme.font(.footnote).weight(.bold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.primary.opacity(0.08), in: .capsule)
                }
            }
            if case .wrong(let tapped) = outcome {
                Text("You tapped: \(tapped)")
                    .font(Theme.bodyFont)
                    .foregroundStyle(Theme.incorrect)
                    .multilineTextAlignment(.center)
            }
            Text(correct ? targetName : "Highlighted: \(targetName)")
                .font(Theme.bodyFont)
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .accessibilityElement(children: .combine)
    }

    private var nextButton: some View {
        Button(action: onNext) {
            HStack(spacing: 6) {
                Text(session.isFinished ? "See Results" : "Next")
                Image(systemName: session.isFinished ? "flag.checkered" : "arrow.right")
            }
            .font(Theme.headingFont)
            .foregroundStyle(Theme.onAccent)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .accessibilityLabel(session.isFinished ? "See Results" : "Next")
    }
}
