import SwiftUI

// MARK: - Progress Store

/// Lightweight, persistent learning record shared by every study mode.
/// Tracks per-structure accuracy, a spaced-repetition schedule per structure
/// (`CardState`, see `ReviewScheduler`), lifetime totals, the best single-session streak,
/// the structures Learn mode flagged for review, and where each Learn deck stands.
/// Backed by `UserDefaults` as a single JSON blob.
@MainActor
@Observable
final class ProgressStore {
    static let shared = ProgressStore()

    struct StructureStat: Codable {
        var seen: Int = 0
        var correct: Int = 0
        var wrong: Int = 0
        var accuracy: Double { seen == 0 ? 0 : Double(correct) / Double(seen) }
    }

    private(set) var stats: [String: StructureStat] = [:]   // keyed by baseName
    /// Review schedule, keyed by baseName. A structure has one once it's been answered in a
    /// quiz or studied in Learn.
    private(set) var cards: [String: CardState] = [:]
    /// Learn deck progress, keyed by `StudyRegion.rawValue`.
    private(set) var decks: [String: DeckProgress] = [:]
    /// Longest run of correct answers within one quiz session.
    private(set) var bestStreak: Int = 0
    private(set) var totalAnswered: Int = 0
    private(set) var totalCorrect: Int = 0
    /// baseNames the user marked "Study again" in Learn mode, oldest first. Quizzes ask these
    /// first; a structure leaves the queue once it's answered correctly in a quiz.
    private(set) var reviewQueue: [String] = []

    private let defaults: UserDefaults
    /// The key predates spaced repetition; `Persisted.version` tells the formats apart.
    private let defaultsKey = "cortiquiz.progress.v1"
    /// 2: anatomical names (`AnatomyNames`), review schedule and Learn decks.
    private static let version = 2

    /// `now` is when older saved progress gets its first review dates (tests fix it).
    init(defaults: UserDefaults = .standard, now: Date = .now) {
        self.defaults = defaults
        load(now: now)
    }

    // MARK: Recording

    /// Record one answered quiz question. `streak` is the session's current streak
    /// after this answer.
    func record(baseName: String, correct: Bool, streak: Int, now: Date = .now) {
        var stat = stats[baseName] ?? StructureStat()
        stat.seen += 1
        if correct {
            stat.correct += 1
            totalCorrect += 1
            reviewQueue.removeAll { $0 == baseName }
        } else {
            stat.wrong += 1
        }
        stats[baseName] = stat
        cards[baseName] = ReviewScheduler.answered(cards[baseName], correct: correct, now: now)
        totalAnswered += 1
        bestStreak = max(bestStreak, streak)
        save()
    }

    /// Learn mode's "Study again": queue a structure to come up first in the next quiz, and
    /// make it due now.
    func flagForReview(_ baseName: String, now: Date = .now) {
        if !reviewQueue.contains(baseName) { reviewQueue.append(baseName) }
        cards[baseName] = ReviewScheduler.studyAgain(cards[baseName], now: now)
        save()
    }

    /// Learn mode's "Got it": an unseen structure is due tomorrow, a due one waits until
    /// tomorrow. Accuracy is untouched (it's quiz answers only).
    func markLearned(_ baseName: String, now: Date = .now) {
        let card = ReviewScheduler.gotIt(cards[baseName], now: now)
        guard card != cards[baseName] else { return }
        cards[baseName] = card
        save()
    }

    // MARK: Schedule

    /// Whether `baseName` has a review date that has passed.
    func isDue(_ baseName: String, now: Date = .now) -> Bool {
        ReviewScheduler.isDue(cards[baseName], now: now)
    }

    /// Never answered in a quiz nor studied in Learn.
    func isUnseen(_ baseName: String) -> Bool {
        cards[baseName] == nil && (stats[baseName]?.seen ?? 0) == 0
    }

    /// Every due baseName, most overdue first.
    func dueBaseNames(now: Date = .now) -> [String] {
        cards
            .filter { $0.value.due <= now }
            .sorted { $0.value.due != $1.value.due ? $0.value.due < $1.value.due : $0.key < $1.key }
            .map { $0.key }
    }

    /// How many structures are due.
    func dueCount(now: Date = .now) -> Int {
        cards.values.count(where: { $0.due <= now })
    }

    /// Anything recorded: quiz answers, Learn ratings or flags.
    var hasProgress: Bool { totalAnswered > 0 || !cards.isEmpty || !reviewQueue.isEmpty }

    var accuracy: Double { totalAnswered == 0 ? 0 : Double(totalCorrect) / Double(totalAnswered) }

    // MARK: Mastery

    /// How well a structure is known, from its review schedule.
    enum Mastery: Int, Comparable {
        /// Never answered in a quiz nor studied in Learn.
        case unseen
        /// Started, but not yet known for long (or neglected since).
        case learning
        /// Reviewed at an interval of a week or more, not long overdue, and not waiting
        /// for review.
        case mastered

        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    func mastery(of baseName: String, now: Date = .now) -> Mastery {
        if isUnseen(baseName) { return .unseen }
        if ReviewScheduler.isMastered(cards[baseName], now: now), !reviewQueue.contains(baseName) {
            return .mastered
        }
        return .learning
    }

    /// Every structure that isn't `.unseen`, keyed by baseName.
    var masteryByName: [String: Mastery] { masteries(now: .now) }

    /// `masteryByName` at `now`.
    func masteries(now: Date) -> [String: Mastery] {
        let names = Set(cards.keys).union(stats.keys)
        var result: [String: Mastery] = [:]
        for name in names {
            let level = self.mastery(of: name, now: now)
            if level != .unseen { result[name] = level }
        }
        return result
    }

    var masteredCount: Int { countMastered(now: .now) }

    /// `masteredCount` at `now`.
    func countMastered(now: Date) -> Int {
        cards.keys.count(where: { self.mastery(of: $0, now: now) == .mastered })
    }

    /// Structures you miss most often (seen a few times, with at least one miss),
    /// worst accuracy first.
    func weakestStructures(limit: Int = 3) -> [String] {
        stats
            .filter { $0.value.seen >= 2 && $0.value.wrong > 0 }
            .sorted { $0.value.accuracy < $1.value.accuracy }
            .prefix(limit)
            .map { $0.key }
    }

    // MARK: Learn decks

    /// The saved pass through `region`'s Learn deck, if any.
    func deck(for region: StudyRegion) -> DeckProgress? {
        decks[region.rawValue]
    }

    /// Save (or with nil, forget) where `region`'s Learn deck stands.
    func saveDeck(_ deck: DeckProgress?, for region: StudyRegion) {
        guard decks[region.rawValue] != deck else { return }
        decks[region.rawValue] = deck
        save()
    }

    /// Forget everything: stats, schedule, streak, the review queue and Learn decks.
    func reset() {
        stats = [:]
        cards = [:]
        decks = [:]
        bestStreak = 0
        totalAnswered = 0
        totalCorrect = 0
        reviewQueue = []
        defaults.removeObject(forKey: defaultsKey)
    }

    // MARK: Persistence

    private struct Persisted: Codable {
        var stats: [String: StructureStat]
        var bestStreak: Int
        var totalAnswered: Int
        var totalCorrect: Int
        /// Optional so blobs saved before Learn-mode review existed still decode.
        var reviewQueue: [String]?
        /// The rest arrived with version 2; absent in older blobs.
        var version: Int?
        var cards: [String: CardState]?
        var decks: [String: DeckProgress]?
    }

    private func save() {
        let snapshot = Persisted(
            stats: stats,
            bestStreak: bestStreak,
            totalAnswered: totalAnswered,
            totalCorrect: totalCorrect,
            reviewQueue: reviewQueue,
            version: Self.version,
            cards: cards,
            decks: decks
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: defaultsKey)
        }
    }

    private func load(now: Date) {
        guard let data = defaults.data(forKey: defaultsKey),
              let snapshot = try? JSONDecoder().decode(Persisted.self, from: data)
        else { return }
        stats = snapshot.stats
        bestStreak = snapshot.bestStreak
        totalAnswered = snapshot.totalAnswered
        totalCorrect = snapshot.totalCorrect
        reviewQueue = snapshot.reviewQueue ?? []
        cards = snapshot.cards ?? [:]
        decks = snapshot.decks ?? [:]
        if (snapshot.version ?? 1) < Self.version {
            migrateFromVersion1(now: now)
            save()
        }
    }

    /// Progress saved under the atlas's names, before review schedules: rename (merging the
    /// stats of names that became one), then give every structure studied a schedule from
    /// its record, due now. What the old rules called mastered starts at a week's interval,
    /// so it stays mastered if reviewed within the week; the rest starts at a day.
    private func migrateFromVersion1(now: Date) {
        let rename = AnatomyNames.legacyBaseNames
        var merged: [String: StructureStat] = [:]
        for (name, stat) in stats {
            let newName = rename[name] ?? name
            var total = merged[newName] ?? StructureStat()
            total.seen += stat.seen
            total.correct += stat.correct
            total.wrong += stat.wrong
            merged[newName] = total
        }
        stats = merged

        var queue: [String] = []
        for name in reviewQueue.map({ rename[$0] ?? $0 }) where !queue.contains(name) {
            queue.append(name)
        }
        reviewQueue = queue

        for (name, stat) in stats where cards[name] == nil && stat.seen > 0 {
            let wasMastered = stat.correct >= 2 && stat.accuracy >= 0.8 && !reviewQueue.contains(name)
            cards[name] = CardState(
                interval: wasMastered ? ReviewScheduler.masteredInterval : ReviewScheduler.firstInterval,
                due: now
            )
        }
        for name in reviewQueue where cards[name] == nil {
            cards[name] = CardState(due: now)
        }
    }
}
