import Foundation
import SwiftUI
import Testing
@testable import CortiQuizSwift

/// Deterministic RNG so random tiers can be tested.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

private let day = ReviewScheduler.day
private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

private func days(_ n: Double, after date: Date = start) -> Date {
    date.addingTimeInterval(n * day)
}

// MARK: - Scheduler

struct ReviewSchedulerTests {

    @Test func correctAnswersGrowTheIntervalOneThreeThenTimesEase() {
        var card = ReviewScheduler.answered(nil, correct: true, now: start)
        #expect(card.interval == 1)
        #expect(card.due == days(1))

        card = ReviewScheduler.answered(card, correct: true, now: days(1))
        #expect(card.interval == 3)
        #expect(card.due == days(4))

        card = ReviewScheduler.answered(card, correct: true, now: days(4))
        #expect(card.interval == 7.5)
        #expect(card.due == days(11.5))
        #expect(card.ease == ReviewScheduler.startingEase)
        #expect(card.lapses == 0)
    }

    @Test func aWrongAnswerStartsOverInTenMinutes() {
        var card = CardState(interval: 7.5, due: days(10))
        card = ReviewScheduler.answered(card, correct: false, now: days(10))
        #expect(card.interval == 0)
        #expect(card.due == days(10).addingTimeInterval(10 * 60))
        #expect(abs(card.ease - 2.3) < 1e-9)
        #expect(card.lapses == 1)

        card = ReviewScheduler.answered(card, correct: true, now: days(10.01))
        #expect(card.interval == 1)
    }

    @Test func easeNeverDropsBelowTheFloor() {
        var card: CardState? = nil
        for i in 0..<10 {
            card = ReviewScheduler.answered(card, correct: false, now: days(Double(i)))
        }
        #expect(card?.ease == ReviewScheduler.minimumEase)
        #expect(card?.lapses == 10)
    }

    @Test func answeringALearnedCardEarlyKeepsItsSchedule() {
        let card = CardState(interval: 3, due: days(3))
        #expect(ReviewScheduler.answered(card, correct: true, now: days(1)) == card)
        // A miss still counts, early or not.
        #expect(ReviewScheduler.answered(card, correct: false, now: days(1)).interval == 0)
    }

    @Test func gotItStartsAnUnseenCardAndPostponesADueOne() {
        let new = ReviewScheduler.gotIt(nil, now: start)
        #expect(new.due == days(1))
        #expect(new.lapses == 0)

        let due = CardState(interval: 3, due: start)
        let postponed = ReviewScheduler.gotIt(due, now: days(2))
        #expect(postponed.due == days(3))
        #expect(postponed.interval == 3)

        let notDue = CardState(interval: 3, due: days(5))
        #expect(ReviewScheduler.gotIt(notDue, now: start) == notDue)
    }

    @Test func studyAgainMakesACardDueNow() {
        let card = CardState(interval: 10, due: days(10))
        let flagged = ReviewScheduler.studyAgain(card, now: start)
        #expect(flagged.due == start)
        #expect(ReviewScheduler.isDue(flagged, now: start))
        #expect(ReviewScheduler.isDue(ReviewScheduler.studyAgain(nil, now: start), now: start))
    }

    @Test func masteryNeedsAWeekAndFadesWhenNeglected() {
        #expect(!ReviewScheduler.isMastered(nil, now: start))
        #expect(!ReviewScheduler.isMastered(CardState(interval: 3, due: days(3)), now: start))

        let card = CardState(interval: 7.5, due: days(7.5))
        #expect(ReviewScheduler.isMastered(card, now: start))
        #expect(ReviewScheduler.isMastered(card, now: days(15)))      // overdue by 7.5 days
        #expect(!ReviewScheduler.isMastered(card, now: days(15.1)))   // overdue by more
    }
}

// MARK: - Study order

struct StudyOrderTests {

    @Test func flaggedThenDueThenUnseenThenTheRest() {
        var rng = SeededGenerator(state: 7)
        let names = ["a", "b", "c", "d", "e", "f"]
        for _ in 0..<20 {
            let order = StudyOrder.arrange(
                names, flagged: ["d", "zz"], due: ["e", "d", "b"], unseen: ["a", "c"], using: &rng
            )
            #expect(order.count == names.count)
            #expect(Set(order) == Set(names))
            #expect(Array(order.prefix(3)) == ["d", "e", "b"])
            #expect(Set(order[3..<5]) == ["a", "c"])
            #expect(order[5] == "f")
        }
    }
}

// MARK: - Target picker

@MainActor
struct QuizTargetPickerTests {
    let names = ["amygdala", "hippocampus", "pons", "putamen"]

    @Test func flaggedStructuresComeFirstInQueueOrder() {
        let pick = QuizTargetPicker.pick(from: names, flagged: ["pons", "amygdala"], due: ["putamen"], unseen: [], exclude: [])
        #expect(pick == "pons")
    }

    @Test func alreadyAskedFlaggedStructuresAreSkipped() {
        let pick = QuizTargetPicker.pick(from: names, flagged: ["pons", "amygdala"], due: [], unseen: [], exclude: ["pons"])
        #expect(pick == "amygdala")
    }

    @Test func dueStructuresComeNextMostOverdueFirst() {
        let pick = QuizTargetPicker.pick(from: names, flagged: ["insula"], due: ["putamen", "pons"], unseen: ["amygdala"], exclude: [])
        #expect(pick == "putamen")
        let next = QuizTargetPicker.pick(from: names, flagged: [], due: ["putamen", "pons"], unseen: [], exclude: ["putamen"])
        #expect(next == "pons")
    }

    @Test func unseenStructuresComeBeforeTheRest() {
        var rng = SeededGenerator(state: 3)
        for _ in 0..<30 {
            let pick = QuizTargetPicker.pick(
                from: names, flagged: [], due: [], unseen: ["hippocampus", "putamen"], exclude: ["putamen"], using: &rng
            )
            #expect(pick == "hippocampus")
        }
    }

    @Test func neverRepeatsWithinASession() {
        for _ in 0..<50 {
            let pick = QuizTargetPicker.pick(from: names, flagged: [], due: [], unseen: [], exclude: ["amygdala", "pons", "putamen"])
            #expect(pick == "hippocampus")
        }
    }

    @Test func fallsBackToTheWholePoolOnceEverythingWasAsked() {
        #expect(QuizTargetPicker.pick(from: names, flagged: [], due: [], unseen: [], exclude: Set(names)) != nil)
        #expect(QuizTargetPicker.pick(from: [], flagged: ["pons"], due: ["pons"], unseen: ["pons"], exclude: []) == nil)
    }

    @Test func picksWithAStoresFlagsAndSchedule() {
        let suite = "cortiquiz.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = ProgressStore(defaults: defaults)
        store.record(baseName: "pons", correct: false, streak: 0, now: start)       // due in 10 min
        store.record(baseName: "putamen", correct: true, streak: 1, now: start)     // due tomorrow
        store.record(baseName: "amygdala", correct: true, streak: 2, now: start)    // due tomorrow

        // An hour later only pons is due.
        #expect(QuizTargetPicker.pick(from: names, store: store, exclude: [], now: start.addingTimeInterval(3600)) == "pons")
        // With pons asked, hippocampus is the only one never studied.
        #expect(QuizTargetPicker.pick(from: names, store: store, exclude: ["pons"], now: start.addingTimeInterval(3600)) == "hippocampus")
        // Flagged beats due.
        store.flagForReview("amygdala", now: start)
        #expect(QuizTargetPicker.pick(from: names, store: store, exclude: [], now: start.addingTimeInterval(3600)) == "amygdala")
    }
}

// MARK: - Progress store

@MainActor
struct ProgressStoreTests {
    let defaults: UserDefaults

    init() {
        let suite = "cortiquiz.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
    }

    @Test func recordsAndPersistsStatsAndSchedule() {
        let store = ProgressStore(defaults: defaults)
        store.record(baseName: "putamen", correct: false, streak: 0, now: start)
        store.record(baseName: "putamen", correct: true, streak: 1, now: start)
        store.record(baseName: "pons", correct: true, streak: 2, now: start)

        let reloaded = ProgressStore(defaults: defaults)
        #expect(reloaded.totalAnswered == 3)
        #expect(reloaded.totalCorrect == 2)
        #expect(reloaded.stats["putamen"]?.wrong == 1)
        #expect(reloaded.weakestStructures() == ["putamen"])
        #expect(reloaded.cards["pons"] == CardState(interval: 1, due: days(1)))
        #expect(reloaded.cards["putamen"]?.lapses == 1)
    }

    @Test func bestStreakIsTheBestSessionStreak() {
        let store = ProgressStore(defaults: defaults)
        store.record(baseName: "a", correct: true, streak: 3)
        store.record(baseName: "b", correct: true, streak: 1)   // new session
        #expect(store.bestStreak == 3)
    }

    @Test func reviewQueueClearsOnlyOnACorrectQuizAnswer() {
        let store = ProgressStore(defaults: defaults)
        store.flagForReview("amygdala")
        store.flagForReview("pons")
        store.flagForReview("amygdala")
        #expect(store.reviewQueue == ["amygdala", "pons"])

        store.record(baseName: "amygdala", correct: false, streak: 0)
        #expect(store.reviewQueue == ["amygdala", "pons"])
        store.record(baseName: "amygdala", correct: true, streak: 1)
        #expect(ProgressStore(defaults: defaults).reviewQueue == ["pons"])
    }

    @Test func dueCardsAreListedMostOverdueFirst() {
        let store = ProgressStore(defaults: defaults)
        store.record(baseName: "pons", correct: true, streak: 1, now: start)            // due day 1
        store.record(baseName: "putamen", correct: true, streak: 1, now: days(0.5))     // due day 1.5
        store.record(baseName: "insula", correct: true, streak: 1, now: days(5))        // due day 6
        store.flagForReview("amygdala", now: days(1.2))                                 // due day 1.2

        #expect(store.dueBaseNames(now: days(0.9)).isEmpty)
        #expect(store.dueBaseNames(now: days(2)) == ["pons", "amygdala", "putamen"])
        #expect(store.dueCount(now: days(2)) == 3)
        #expect(store.isDue("pons", now: days(2)))
        #expect(!store.isDue("insula", now: days(2)))
        #expect(!store.isDue("hippocampus", now: days(2)))
    }

    @Test func gotItSchedulesWithoutTouchingAccuracy() {
        let store = ProgressStore(defaults: defaults)
        #expect(store.isUnseen("pons"))
        store.markLearned("pons", now: start)
        #expect(!store.isUnseen("pons"))
        #expect(store.totalAnswered == 0)
        #expect(store.stats["pons"]?.seen == nil)
        #expect(!store.isDue("pons", now: days(0.9)))
        #expect(store.isDue("pons", now: days(1)))
        #expect(store.mastery(of: "pons", now: start) == .learning)
        #expect(store.hasProgress)
    }

    @Test func masteryComesWithAWeekLongIntervalAndFades() {
        let store = ProgressStore(defaults: defaults)
        #expect(store.mastery(of: "pons", now: start) == .unseen)

        store.record(baseName: "pons", correct: true, streak: 1, now: start)        // 1 day
        #expect(store.mastery(of: "pons", now: start) == .learning)
        store.record(baseName: "pons", correct: true, streak: 1, now: days(1))      // 3 days
        store.record(baseName: "pons", correct: true, streak: 1, now: days(4))      // 7.5 days, due 11.5
        #expect(store.mastery(of: "pons", now: days(4)) == .mastered)
        #expect(store.countMastered(now: days(4)) == 1)
        #expect(store.masteries(now: days(4)) == ["pons": .mastered])
        // Neglected for more than its interval past due: back to learning.
        #expect(store.mastery(of: "pons", now: days(19.1)) == .learning)
        #expect(store.masteries(now: days(19.1)) == ["pons": .learning])

        store.record(baseName: "pons", correct: false, streak: 0, now: days(11.5))
        #expect(store.mastery(of: "pons", now: days(11.5)) == .learning)
    }

    @Test func flaggedStructuresAreNotMastered() {
        let store = ProgressStore(defaults: defaults)
        store.record(baseName: "pons", correct: true, streak: 1, now: start)
        store.record(baseName: "pons", correct: true, streak: 1, now: days(1))
        store.record(baseName: "pons", correct: true, streak: 1, now: days(4))
        #expect(store.mastery(of: "pons", now: days(4)) == .mastered)
        store.flagForReview("pons", now: days(4))
        #expect(store.mastery(of: "pons", now: days(4)) == .learning)
    }

    @Test func learnDecksPersist() {
        let store = ProgressStore(defaults: defaults)
        let deck = DeckProgress(remaining: ["pons", "insula"], learned: ["putamen"], struggled: ["pons"])
        store.saveDeck(deck, for: .cerebellum)
        let reloaded = ProgressStore(defaults: defaults)
        #expect(reloaded.deck(for: .cerebellum) == deck)
        #expect(reloaded.deck(for: .cortex) == nil)
        reloaded.saveDeck(nil, for: .cerebellum)
        #expect(ProgressStore(defaults: defaults).deck(for: .cerebellum) == nil)
    }

    @Test func resetForgetsEverything() {
        let store = ProgressStore(defaults: defaults)
        store.record(baseName: "pons", correct: true, streak: 5)
        store.flagForReview("amygdala")
        store.markLearned("insula")
        store.saveDeck(DeckProgress(remaining: ["pons"], learned: [], struggled: []), for: .all)
        store.reset()

        for s in [store, ProgressStore(defaults: defaults)] {
            #expect(s.totalAnswered == 0)
            #expect(s.bestStreak == 0)
            #expect(s.reviewQueue.isEmpty)
            #expect(s.stats.isEmpty)
            #expect(s.cards.isEmpty)
            #expect(s.decks.isEmpty)
            #expect(!s.hasProgress)
        }
    }

    // MARK: Older saved progress

    @Test func loadsProgressSavedBeforeTheReviewQueueExisted() throws {
        let legacy = #"{"stats":{"putamen":{"seen":3,"correct":1,"wrong":2}},"bestStreak":4,"totalAnswered":3,"totalCorrect":1}"#
        defaults.set(Data(legacy.utf8), forKey: "cortiquiz.progress.v1")

        let store = ProgressStore(defaults: defaults, now: start)
        #expect(store.totalAnswered == 3)
        #expect(store.bestStreak == 4)
        #expect(store.reviewQueue.isEmpty)
        #expect(store.weakestStructures() == ["putamen"])
        #expect(store.cards["putamen"] == CardState(interval: 1, due: start))
    }

    @Test func migratesAtlasNamesAndSeedsTheSchedule() throws {
        // Version 1: atlas codes, several of which are now one item, and no schedule.
        let legacy = #"""
        {"stats":{
            "VIIA crusI-l1":{"seen":2,"correct":2,"wrong":0},
            "VIIA crusI-m":{"seen":3,"correct":2,"wrong":1},
            "aqueduct":{"seen":4,"correct":4,"wrong":0},
            "putamen":{"seen":1,"correct":0,"wrong":1}},
         "bestStreak":6,"totalAnswered":10,"totalCorrect":8,
         "reviewQueue":["IV-v","V-v","pons"]}
        """#
        defaults.set(Data(legacy.utf8), forKey: "cortiquiz.progress.v1")

        let store = ProgressStore(defaults: defaults, now: start)
        let crus = try #require(store.stats["crus I (VIIA)"])
        #expect(crus.seen == 5)
        #expect(crus.correct == 4)
        #expect(crus.wrong == 1)
        #expect(store.stats["VIIA crusI-l1"]?.seen == nil)
        #expect(store.stats["cerebral aqueduct"]?.correct == 4)
        #expect(store.reviewQueue == ["culmen (vermis IV–V)", "pons"])
        #expect(store.bestStreak == 6)
        #expect(store.totalAnswered == 10)

        // Mastered by the old rule (≥ 2 correct at ≥ 80%): a week's interval, due now.
        #expect(store.cards["crus I (VIIA)"] == CardState(interval: 7, due: start))
        #expect(store.cards["cerebral aqueduct"] == CardState(interval: 7, due: start))
        #expect(store.mastery(of: "cerebral aqueduct", now: start) == .mastered)
        // Learning: a day.
        #expect(store.cards["putamen"] == CardState(interval: 1, due: start))
        // Flagged but never quizzed: due now.
        #expect(store.cards["pons"]?.due == start)
        #expect(store.dueCount(now: start) == 5)

        // Saved in the new format: loading again changes nothing.
        let reloaded = ProgressStore(defaults: defaults, now: days(30))
        #expect(reloaded.stats["crus I (VIIA)"]?.seen == 5)
        #expect(reloaded.cards == store.cards)
    }
}

// MARK: - Scoped names

@MainActor
struct ScopedNamesTests {

    private func structure(_ id: String, _ name: String, path: [String]) -> BrainStructure {
        BrainStructure(id: id, name: name, color: .white, modelFileName: nil,
                       hierarchyPath: path, isGroup: false, memberIDs: [])
    }

    @Test func poolsFollowTheScopeAndFallBackToEverything() {
        let suite = "cortiquiz.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let store = ProgressStore(defaults: defaults)

        let cerebellum = ["Brain", "rhombencephalon", "metencephalon", "cerebellum", "vermis"]
        let midbrain = ["Brain", "midbrain"]
        let names = ScopedNames([
            structure("#1", "nodulus (vermis X)", path: cerebellum),
            structure("#2", "uvula (vermis IX)", path: cerebellum),
            structure("#3", "left dentate nucleus", path: cerebellum + ["left cerebellar hemisphere"]),
            structure("#4", "right dentate nucleus", path: cerebellum + ["right cerebellar hemisphere"]),
            structure("#5", "pons", path: ["Brain", "rhombencephalon", "metencephalon"]),
            structure("#6", "left red nucleus", path: midbrain + ["left side of midbrain"]),
        ])
        #expect(names.names(in: .all).count == 5)
        #expect(names.names(in: .cerebellum) == ["dentate nucleus", "nodulus (vermis X)", "uvula (vermis IX)"])
        #expect(names.names(in: .brainstem) == ["pons", "red nucleus"])

        let counts = names.counts(store: store, now: start)
        #expect(counts[.region(.cerebellum)] == 3)
        #expect(counts[.region(.cortex)] == 0)
        #expect(counts[.due] == 0)

        // Too few for the MRI quiz's minimum of 4: every region instead.
        let small = names.sessionPool(for: .region(.cerebellum), minimum: 4, store: store, now: start)
        #expect(small.scope == .region(.all))
        #expect(small.names.count == 5)
        let fine = names.sessionPool(for: .region(.cerebellum), store: store, now: start)
        #expect(fine.scope == .region(.cerebellum))

        // Nothing due: every region. Something due: just that, even if under the minimum.
        #expect(names.sessionPool(for: .due, minimum: 4, store: store, now: start).scope == .region(.all))
        store.flagForReview("pons", now: start)
        let due = names.sessionPool(for: .due, minimum: 4, store: store, now: start)
        #expect(due.scope == .due)
        #expect(due.names == ["pons"])
    }

    @Test func subtitlesNameTheScopeUnlessItsEverything() {
        let session = QuizSession(length: 10)
        #expect(QuizSubtitle.text(scope: .region(.all), session: session, showingFeedback: false) == "Question 1 of 10")
        #expect(QuizSubtitle.text(scope: .region(.cerebellum), session: session, showingFeedback: false) == "Cerebellum · Question 1 of 10")
        #expect(QuizSubtitle.text(scope: .due, session: session, showingFeedback: false) == "Due now · Question 1 of 10")
    }
}
