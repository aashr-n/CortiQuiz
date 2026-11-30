import SwiftUI
import SceneKit

// MARK: - Learn Card

/// One study card. Hemisphere pairs are merged into a single card (both nodes
/// highlight together), mirroring how the quizzes treat left/right as one answer.
fileprivate struct LearnCard: Identifiable, Hashable {
    let id: String          // baseName, unique per card
    var baseName: String { id }
    let nodeIDs: [String]
    let hierarchyPath: [String]
    /// Highlights on both sides of the brain (left + right exist). Midline structures made
    /// of several atlas pieces (vermis lobules, the third ventricle) share one name, so
    /// they aren't pairs.
    let hasPair: Bool
    var displayName: String { baseName.sentenceCased }
    /// Where it sits in the atlas; a pair's path drops "left"/"right".
    var breadcrumb: String { BrainStructure.breadcrumb(hierarchyPath, bothSides: hasPair) }
    /// Broad region, shown as an optional hint (the immediate parent group).
    var region: String {
        let parent = hierarchyPath.last ?? ""
        return (hasPair ? BrainStructure.computeBaseName(parent) : parent).sentenceCased
    }
}

// MARK: - Learn ViewModel

/// Flashcard study mode: one structure is highlighted in the ghost brain, you try
/// to recall it, then reveal the answer and self-rate. No score, no time pressure —
/// "Study again" simply re-queues the card until you mark it known.
///
/// One deck per region (`StudyRegion`), ordered flagged → due → unseen → the rest. Where a
/// deck stands is saved after every card (`ProgressStore.saveDeck`), so leaving and coming
/// back resumes it; a finished deck starts a fresh pass next time.
@MainActor @Observable
final class LearnViewModel {
    var scene = SCNScene()
    var isLoading = true
    var loadFailed = false
    var recenterTrigger = false
    private(set) var explodeFactor: Float = 0

    fileprivate var currentCard: LearnCard?
    var revealed = false
    var hintShown = false
    var sessionComplete = false
    /// The deck being studied; the view persists it (`StudyScope.storageKey`).
    private(set) var region: StudyRegion = .all

    /// Every card, by baseName.
    private var cardsByName: [String: LearnCard] = [:]
    /// Each region's card names, sorted.
    private var namesByRegion: [StudyRegion: [String]] = [:]
    /// Cards still to come this pass, after the current one.
    private var queue: [LearnCard] = []
    /// Cards marked "Got it" this pass, in order.
    private(set) var learned: [String] = []
    /// Cards that needed more than one look this pass (study-again presses).
    private(set) var struggled: [String] = []

    var totalCount: Int { namesByRegion[region]?.count ?? 0 }
    var learnedCount: Int { learned.count }

    private var structureNodes: [String: SCNNode] = [:]
    private var explodeLayout = ExplodeLayout()
    private var hasLoaded = false

    /// Builds the scene off the main actor and opens `region`'s deck. Runs from SwiftUI's
    /// `.task`, so leaving the screen mid-load cancels it and a later visit starts over.
    func load(region: StudyRegion) async {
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

        scene = loaded.scene
        structureNodes = loaded.nodes
        explodeLayout = loaded.explodeLayout
        buildCards(from: loaded.structures)
        openDeck()
        isLoading = false
    }

    /// Merge hemisphere pairs into one card per base name, and file each under its region.
    private func buildCards(from structures: [BrainStructure]) {
        var cards: [String: LearnCard] = [:]
        var byRegion: [StudyRegion: [String]] = [:]
        for (base, members) in Dictionary(grouping: structures, by: \.baseName) {
            cards[base] = LearnCard(
                id: base,
                nodeIDs: members.map(\.id),
                hierarchyPath: members.first?.hierarchyPath ?? [],
                hasPair: Set(members.map(\.name)).count > 1
            )
            byRegion[.all, default: []].append(base)
            if let first = members.first, let home = StudyRegion.region(of: first) {
                byRegion[home, default: []].append(base)
            }
        }
        cardsByName = cards
        namesByRegion = byRegion.mapValues { $0.sorted() }
    }

    // MARK: Decks

    /// Cards in each region, for the scope menu.
    var scopeCounts: [StudyScope: Int] {
        var counts: [StudyScope: Int] = [:]
        for region in StudyRegion.allCases { counts[.region(region)] = namesByRegion[region]?.count ?? 0 }
        return counts
    }

    /// The scope menu's line under a region: how far its deck has come, if started.
    func deckDetail(for scope: StudyScope) -> String? {
        guard let deckRegion = scope.region else { return nil }
        let total = namesByRegion[deckRegion]?.count ?? 0
        if deckRegion == region {
            return sessionComplete ? "Deck complete" : "\(learned.count) of \(total) learned"
        }
        guard let saved = ProgressStore.shared.deck(for: deckRegion) else { return nil }
        if saved.isComplete { return "Deck complete" }
        return saved.learned.isEmpty ? nil : "\(saved.learned.count) of \(total) learned"
    }

    /// Switch to another region's deck, where it was left. The current deck is already saved.
    func changeRegion(_ newRegion: StudyRegion) {
        guard newRegion != region, !isLoading else { return }
        region = newRegion
        openDeck()
    }

    /// Resume the region's saved pass, or start a fresh one if there's none or it's done.
    private func openDeck() {
        sessionComplete = false
        setExplode(0)
        let names = namesByRegion[region] ?? []
        let inDeck = Set(names)

        if let saved = ProgressStore.shared.deck(for: region), !saved.isComplete {
            learned = Self.unique(saved.learned.filter(inDeck.contains))
            struggled = Self.unique(saved.struggled.filter(inDeck.contains))
            let done = Set(learned)
            var order = Self.unique(saved.remaining.filter { inDeck.contains($0) && !done.contains($0) })
            // Cards the saved pass doesn't know (the atlas changed) go last.
            let known = done.union(order)
            order += studyOrder(names.filter { !known.contains($0) })
            queue = order.compactMap { cardsByName[$0] }
            if !queue.isEmpty {
                advance()
                return
            }
        }
        startPass()
    }

    /// A fresh pass through the current region's deck: flagged, due, unseen, then the rest.
    func startSession() {
        sessionComplete = false
        setExplode(0)
        startPass()
    }

    private func startPass() {
        learned = []
        struggled = []
        queue = studyOrder(namesByRegion[region] ?? []).compactMap { cardsByName[$0] }
        advance()
    }

    private func studyOrder(_ names: [String]) -> [String] {
        let store = ProgressStore.shared
        return StudyOrder.arrange(
            names,
            flagged: store.reviewQueue,
            due: store.dueBaseNames(),
            unseen: Set(names.filter { store.isUnseen($0) })
        )
    }

    /// `names` without repeats, first occurrence kept.
    private static func unique(_ names: [String]) -> [String] {
        var seen: Set<String> = []
        return names.filter { seen.insert($0).inserted }
    }

    /// Save where the deck stands: the card on screen first, then the queue.
    private func saveDeck() {
        let remaining = (currentCard.map { [$0.baseName] } ?? []) + queue.map(\.baseName)
        ProgressStore.shared.saveDeck(
            DeckProgress(remaining: remaining, learned: learned, struggled: struggled),
            for: region
        )
    }

    func reveal() {
        guard !revealed else { return }
        Theme.tapHaptic()
        revealed = true
        applyHighlight()
    }

    func showHint() {
        guard !hintShown else { return }
        Theme.tapHaptic()
        hintShown = true
    }

    /// Mark the current card learned (it's due tomorrow if it was new or due) and move on.
    func markKnown() {
        guard let card = currentCard else { return }
        Theme.successHaptic()
        if !learned.contains(card.baseName) { learned.append(card.baseName) }
        ProgressStore.shared.markLearned(card.baseName)
        advance()
    }

    /// Re-queue the current card so it comes back around later this pass, and flag it so
    /// the next quiz asks it first.
    func markReview() {
        guard let card = currentCard else { return }
        Theme.tapHaptic()
        if !struggled.contains(card.baseName) { struggled.append(card.baseName) }
        ProgressStore.shared.flagForReview(card.baseName)
        queue.append(card)
        advance()
    }

    private func advance() {
        revealed = false
        hintShown = false
        guard !queue.isEmpty else {
            currentCard = nil
            saveDeck()
            sessionComplete = true
            return
        }
        currentCard = queue.removeFirst()
        saveDeck()
        applyHighlight()
    }

    private func applyHighlight() {
        guard let card = currentCard else { return }
        let targets = Set(card.nodeIDs)
        let highlight = revealed ? SceneColors.revealed : SceneColors.target

        // No fade for the first card: the scene isn't on screen yet.
        restyleNodes(structureNodes, duration: isLoading ? 0 : 0.25) { id in
            targets.contains(id) ? .solid(highlight) : .ghost
        }
        // Draw the eye to a new card's structure; small ones are easy to miss.
        for id in card.nodeIDs {
            if revealed { structureNodes[id]?.stopPulse() } else { structureNodes[id]?.pulseHighlight() }
        }
    }

    func setExplode(_ factor: Float) {
        explodeFactor = factor
        explodeLayout.apply(factor, to: structureNodes)
    }
}

// MARK: - Learn View

struct LearnView: View {
    @State private var vm = LearnViewModel()
    /// Shared with the quizzes. Learn studies regions; with "Due now" saved it opens the
    /// all-regions deck (which puts due cards first) and leaves the saved scope alone.
    @AppStorage(StudyScope.storageKey) private var storedScope: StudyScope = .region(.all)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// About the taller face (the answer), so revealing doesn't resize the stage.
    @ScaledMetric(relativeTo: .title2) private var cardHeight: CGFloat = 150

    var body: some View {
        ZStack {
            Theme.stage.ignoresSafeArea()

            if vm.isLoading || vm.loadFailed {
                LoadingStateView(message: "Loading study deck…", failed: vm.loadFailed)
            } else {
                StageLayout {
                    ZStack(alignment: .bottom) {
                        SceneKitView(scene: vm.scene, recenterTrigger: vm.recenterTrigger)
                            .accessibilityLabel("3D brain with one structure highlighted. Rotate to inspect, then reveal the name.")

                        SceneControlsBar(
                            explodeFactor: Binding(get: { vm.explodeFactor }, set: { vm.setExplode($0) }),
                            onRecenter: { vm.recenterTrigger.toggle() }
                        )
                        .padding(12)
                    }
                } panel: {
                    VStack(spacing: 16) {
                        ProgressView(value: Double(vm.learnedCount), total: Double(max(vm.totalCount, 1)))
                            .tint(Theme.accent)
                            .animation(.snappy, value: vm.learnedCount)
                            .accessibilityLabel("Learned \(vm.learnedCount) of \(vm.totalCount)")

                        studyCard
                    }
                }
            }
        }
        .navigationSubtitle(vm.isLoading ? "" : subtitle)
        .toolbar {
            if !vm.isLoading && !vm.loadFailed {
                ToolbarItem(placement: .topBarTrailing) {
                    ScopeMenu(
                        scope: Binding(get: { .region(vm.region) }, set: { if let region = $0.region { vm.changeRegion(region) } }),
                        counts: vm.scopeCounts,
                        detail: { vm.deckDetail(for: $0) }
                    )
                }
            }
        }
        .onChange(of: vm.region) { _, region in storedScope = .region(region) }
        .sessionSummary(isPresented: $vm.sessionComplete) { done in
            completionSummary(onDone: done)
        }
        .task { await vm.load(region: storedScope.region ?? .all) }
    }

    /// "3 of 18 learned", led by the region when it isn't every region.
    private var subtitle: String {
        let progress = "\(vm.learnedCount) of \(vm.totalCount) learned"
        return vm.region == .all ? progress : "\(vm.region.title) · \(progress)"
    }

    // MARK: Study card (front = recall prompt, back = answer + self-rating)

    /// Flips over from the prompt to the answer. Only the face showing is built, so the
    /// answer isn't on screen (or read by VoiceOver) before Reveal.
    private var studyCard: some View {
        ZStack {
            if vm.revealed, let card = vm.currentCard {
                back(card)
                    .transition(reduceMotion ? .opacity : AnyTransition(CardFlip(isBack: true)))
            } else {
                front
                    .transition(reduceMotion ? .opacity : AnyTransition(CardFlip(isBack: false)))
            }
        }
        .frame(minHeight: cardHeight)
        // A new card starts face down without flipping back over. (Inner to the animation
        // below, so it wins when both change.)
        .transaction(value: vm.currentCard?.id) { $0.animation = nil }
        .animation(.spring(duration: 0.55, bounce: 0.2), value: vm.revealed)
    }

    private var front: some View {
        VStack(spacing: 14) {
            Text("What structure is highlighted?")
                .font(Theme.headingFont)
                .multilineTextAlignment(.center)

            Group {
                if let region = vm.currentCard?.region, !region.isEmpty {
                    if vm.hintShown {
                        Label(region, systemImage: "lightbulb.fill")
                            .foregroundStyle(Theme.textSecondary)
                            .transition(.blurReplace)
                    } else {
                        Button("Need a hint?") { vm.showHint() }
                            .transition(.blurReplace)
                    }
                }
            }
            .font(Theme.bodyFont)
            .animation(.easeInOut(duration: 0.2), value: vm.hintShown)

            Button { vm.reveal() } label: {
                Text("Reveal")
                    .font(Theme.headingFont)
                    .foregroundStyle(Theme.onAccent)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
        }
    }

    private func back(_ card: LearnCard) -> some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Text(card.displayName)
                    .font(Theme.titleFont)
                    .multilineTextAlignment(.center)
                if card.hasPair {
                    Label("Both hemispheres", systemImage: "circle.lefthalf.filled")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.textSecondary)
                }
                if !card.breadcrumb.isEmpty {
                    Text(card.breadcrumb)
                        .font(Theme.captionFont)
                        .foregroundStyle(Theme.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                }
            }
            .accessibilityElement(children: .combine)

            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    Button { vm.markReview() } label: {
                        Label("Study again", systemImage: "arrow.uturn.backward")
                            .font(Theme.headingFont)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)

                    Button { vm.markKnown() } label: {
                        Label("Got it", systemImage: "checkmark")
                            .font(Theme.headingFont)
                            .foregroundStyle(Theme.onAccent)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                }
                .controlSize(.large)
            }
        }
    }

    // MARK: Completion

    private func completionSummary(onDone: @escaping () -> Void) -> some View {
        SummarySheet(actionTitle: "Study Again", action: { vm.startSession() }, onDone: onDone) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 60))
                .foregroundStyle(.primary)
                .symbolEffect(.bounce, options: .nonRepeating)
                .accessibilityHidden(true)

            VStack(spacing: 4) {
                Text("Deck Complete")
                    .font(Theme.displayFont)
                Text(vm.region == .all
                     ? "You worked through all \(vm.totalCount) structures."
                     : "\(vm.region.title): you worked through all \(vm.totalCount) structures.")
                    .font(Theme.bodyFont)
                    .foregroundStyle(Theme.textSecondary)
            }
            .multilineTextAlignment(.center)
            .accessibilityElement(children: .combine)

            HStack(spacing: 12) {
                StatTile(label: "First Try", value: "\(vm.totalCount - vm.struggled.count)",
                         icon: "checkmark.circle.fill", color: .secondary)
                StatTile(label: "Studied Again", value: "\(vm.struggled.count)",
                         icon: "arrow.uturn.backward.circle.fill", color: .secondary)
            }

            if !vm.struggled.isEmpty {
                Label {
                    Text("The ones you studied again come up first in your next quiz.")
                } icon: {
                    Image(systemName: "sparkles")
                }
                .font(Theme.bodyFont)
                .foregroundStyle(Theme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Theme.bgCard, in: .rect(cornerRadius: Theme.Metrics.cardRadius))
            }
        }
    }
}

// MARK: - Card Flip

/// One face of a card flipping over its horizontal axis: the front turns away as the back
/// turns in from behind. Each face is only drawn while turned less than 90°, so the two
/// read as one solid card.
private struct CardFlip: Transition {
    let isBack: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        content.modifier(FlipRotation(angle: phase.isIdentity ? 0 : (isBack ? -180 : 180)))
    }
}

private struct FlipRotation: ViewModifier, Animatable {
    var angle: Double

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(angle), axis: (x: 1, y: 0, z: 0), perspective: 0.4)
            .opacity(abs(angle) < 90 ? 1 : 0)
    }
}
