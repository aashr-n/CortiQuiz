import Foundation

// MARK: - Card State

/// Spaced-repetition state of one item (`baseName`), saved by `ProgressStore`.
nonisolated struct CardState: Codable, Equatable, Sendable {
    /// Days from a successful review to the next one; 0 while (re)learning.
    var interval: Double = 0
    /// How fast the interval grows after each successful review once past the first steps.
    var ease: Double = ReviewScheduler.startingEase
    /// When the card should next be reviewed.
    var due: Date
    /// Times the card was answered wrong after being learned (or while learning).
    var lapses: Int = 0
}

// MARK: - Scheduler

/// SM-2-lite. Pure functions of a card's state and the time, so they're easy to test.
///
/// - A correct quiz answer schedules the card 1 day out, then 3 days, then the interval
///   times its ease. Answering a learned card right before it's due doesn't grow the
///   interval (asking it again the same afternoon isn't spaced practice).
/// - A wrong answer sends it back to the start: due again in 10 minutes, ease −0.2 (to
///   1.3 at least), one more lapse.
/// - Learn's "Got it" starts an unseen card (due tomorrow) and moves a due card to
///   tomorrow. "Study again" makes a card due now.
/// - A card is mastered once its interval reaches a week, until it's overdue by more than
///   its interval: neglected cards fade back to learning.
nonisolated enum ReviewScheduler {
    static let startingEase = 2.5
    static let minimumEase = 1.3
    static let easePenalty = 0.2
    /// The first two intervals after a correct answer, in days.
    static let firstInterval = 1.0
    static let secondInterval = 3.0
    /// How soon a missed card comes back.
    static let relearnDelay: TimeInterval = 10 * 60
    /// The interval, in days, from which a card counts as mastered.
    static let masteredInterval = 7.0
    static let day: TimeInterval = 24 * 60 * 60

    /// After a quiz answer.
    static func answered(_ card: CardState?, correct: Bool, now: Date) -> CardState {
        var card = card ?? CardState(due: now)
        if correct {
            // Early review of a learned card: keep the schedule.
            if card.interval >= firstInterval, now < card.due { return card }
            let next: Double
            if card.interval < firstInterval {
                next = firstInterval
            } else if card.interval < secondInterval {
                next = secondInterval
            } else {
                next = card.interval * card.ease
            }
            card.interval = next
            card.due = now.addingTimeInterval(next * day)
        } else {
            card.interval = 0
            card.due = now.addingTimeInterval(relearnDelay)
            card.ease = max(minimumEase, card.ease - easePenalty)
            card.lapses += 1
        }
        return card
    }

    /// Learn's "Got it": an unseen card starts (due tomorrow); a card that's due waits until
    /// tomorrow. Other cards keep their schedule. Never changes ease or lapses.
    static func gotIt(_ card: CardState?, now: Date) -> CardState {
        guard var card else {
            return CardState(interval: firstInterval, due: now.addingTimeInterval(firstInterval * day))
        }
        if card.due <= now { card.due = now.addingTimeInterval(day) }
        return card
    }

    /// Learn's "Study again": due now (and flagged, by `ProgressStore`).
    static func studyAgain(_ card: CardState?, now: Date) -> CardState {
        var card = card ?? CardState(due: now)
        card.due = min(card.due, now)
        return card
    }

    static func isDue(_ card: CardState?, now: Date) -> Bool {
        guard let card else { return false }
        return card.due <= now
    }

    /// Interval of a week or more, and not overdue by more than the interval.
    static func isMastered(_ card: CardState?, now: Date) -> Bool {
        guard let card, card.interval >= masteredInterval else { return false }
        return now.timeIntervalSince(card.due) <= card.interval * day
    }
}

// MARK: - Study Order

/// The order both Learn decks and quiz targets follow: structures flagged "Study again"
/// (oldest flag first), then those due (most overdue first), then ones never studied, then
/// the rest.
nonisolated enum StudyOrder {
    /// Every name in `baseNames` once, flagged → due → unseen (shuffled) → rest (shuffled).
    /// `flagged` and `due` keep their order; names in them but not in `baseNames` are skipped.
    static func arrange<R: RandomNumberGenerator>(
        _ baseNames: [String],
        flagged: [String],
        due: [String],
        unseen: Set<String>,
        using rng: inout R
    ) -> [String] {
        let pool = Set(baseNames)
        var placed: Set<String> = []
        var result: [String] = []
        result.reserveCapacity(pool.count)
        let unseenNames = baseNames.filter { unseen.contains($0) }.shuffled(using: &rng)
        let rest = baseNames.shuffled(using: &rng)
        for name in flagged + due + unseenNames + rest where pool.contains(name) && !placed.contains(name) {
            placed.insert(name)
            result.append(name)
        }
        return result
    }

    static func arrange(_ baseNames: [String], flagged: [String], due: [String], unseen: Set<String>) -> [String] {
        var rng = SystemRandomNumberGenerator()
        return arrange(baseNames, flagged: flagged, due: due, unseen: unseen, using: &rng)
    }
}

// MARK: - Learn Deck Progress

/// Where a Learn pass through one region's deck stands, saved so leaving and coming back
/// resumes it.
nonisolated struct DeckProgress: Codable, Equatable, Sendable {
    /// Cards still to study, next first (the one on screen included).
    var remaining: [String]
    /// Cards marked "Got it" this pass, in order.
    var learned: [String]
    /// Cards that needed "Study again" this pass.
    var struggled: [String]

    var isComplete: Bool { remaining.isEmpty }
}
