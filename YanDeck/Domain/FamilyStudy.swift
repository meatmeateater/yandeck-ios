import Foundation
import SwiftData

extension String {
    var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var wordKey: String { split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased() }
}

struct RecallRecord: Codable {
    let time: Date
    let stage: StudyStep.Kind
    let independent: Bool
    let hinted: Bool
    let firstAcrossDays: Bool
}

extension Flashcard {
    var hasAnswer: Bool {
        (!definition.clean.isEmpty && !definition.contains("請補充解釋")) ||
        backImageFile != nil || (!occlusions.isEmpty && occlusions.allSatisfy { !$0.label.clean.isEmpty })
    }
    var ready: Bool { !isDraft && hasAnswer && (!term.clean.isEmpty || frontImageFile != nil) }
    var scheduled: Bool { ready && occlusions.count <= 1 && studySet?.inToday == true }
    var records: [RecallRecord] {
        guard let history else { return [] }
        return (try? JSONDecoder().decode([RecallRecord].self, from: history)) ?? []
    }
    var needsWork: Bool {
        records.last(where: { $0.stage != .retry && $0.stage != .preview })?.independent == false
    }
    var displayTerm: String { term.clean.isEmpty ? String(localized: "圖片卡", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : term }
    func containsText(_ search: String) -> Bool {
        search.clean.isEmpty || [term, abbreviation, source, notes, definition].contains {
            $0.localizedCaseInsensitiveContains(search.clean)
        }
    }
}

struct StudyStep: Codable, Identifiable {
    enum Kind: String, Codable { case preview, first, review, retry }
    var id = UUID()
    let cardID: UUID
    let stage: Kind
    var hinted = false
    var revealed = false
}

struct DayPlan {
    let due: [Flashcard]
    let fresh: [Flashcard]
    let availableNew: Int
    let introduced: Int
    var count: Int { due.count + fresh.count }
    var roundCount: Int { min(10, count) }

    init(_ all: [Flashcard], now: Date = Date(), limit: Int = FSRSEngine.configuredDailyNewLimit,
         calendar: Calendar = .current) {
        let eligible = all.filter(\.scheduled)
        introduced = all.filter { card in
            card.restoredRecordCount == 0 && (card.introducedAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false)
        }.count
        due = eligible.filter {
            ($0.introducedAt != nil || !FSRSState(card: $0).isNewCard) && $0.nextReviewAt <= now
        }.sorted { $0.nextReviewAt < $1.nextReviewAt }
        let pool = eligible.filter { $0.introducedAt == nil && FSRSState(card: $0).isNewCard }
            .sorted {
                if $0.studySet?.id == $1.studySet?.id { return $0.sortOrder < $1.sortOrder }
                return ($0.studySet?.createdAt ?? .distantPast) > ($1.studySet?.createdAt ?? .distantPast)
            }
        availableNew = pool.count
        fresh = Array(pool.prefix(max(0, limit - introduced)))
    }

    func makeRound() -> StudyRound {
        let old = due.prefix(10)
        let new = fresh.prefix(10 - old.count)
        var steps = old.map { StudyStep(cardID: $0.id, stage: .review) }
        steps += new.map { StudyStep(cardID: $0.id, stage: .preview) }
        // With less than three new cards, leave their first recall for a later visit.
        if new.count >= 3 {
            steps += new.map { StudyStep(cardID: $0.id, stage: .first) }
        }
        return StudyRound(queue: steps, targetIDs: old.map(\.id) + new.map(\.id))
    }
}

struct StudyRound: Codable, Identifiable {
    var id = UUID()
    var queue: [StudyStep]
    // Optional fields allow an existing P0 checkpoint to resume after upgrading.
    var targetIDs: [UUID]?
    var extraPractice: Bool?
    var isPractice: Bool { extraPractice == true }

    static func practice(_ cards: [Flashcard]) -> StudyRound {
        let ids = cards.filter(\.ready).map(\.id).shuffled()
        return StudyRound(queue: ids.map { StudyStep(cardID: $0, stage: .review) },
                          targetIDs: ids, extraPractice: true)
    }

    var completed = 0
    var learned = 0
    var attempts = 0
    var correct = 0
    var missed: [UUID] = []
    var recentCards: [UUID] = []
    var current: StudyStep? { queue.first }

    mutating func reconcile(with cards: [Flashcard], allowance: Int) {
        let eligible = Set(cards.filter(\.scheduled).map(\.id))
        var allowed = allowance
        var skipped = Set<UUID>()
        for id in queue.filter({ $0.stage == .preview }).map(\.cardID) where eligible.contains(id) {
            if allowed > 0 { allowed -= 1 } else { skipped.insert(id) }
        }
        queue.removeAll { !eligible.contains($0.cardID) || skipped.contains($0.cardID) }
        if targetIDs == nil {
            targetIDs = Array(Set(recentCards + missed + queue.map(\.cardID)))
        }
        targetIDs?.removeAll { !eligible.contains($0) || skipped.contains($0) }
        enforceSpacing()
    }

    // Removing a draft or lowering the daily limit can remove the intervening questions.
    // Leave those cards at their existing due date instead of asking them back-to-back.
    private mutating func enforceSpacing() {
        var recent = recentCards
        queue = queue.filter { step in
            if (step.stage == .first || step.stage == .retry) && recent.suffix(2).contains(step.cardID) {
                return false
            }
            recent.append(step.cardID)
            return true
        }
    }

    enum Action { case seen, remember, again, deferCard }
    mutating func advance(_ action: Action, stepID: UUID, card: Flashcard, now: Date) throws {
        guard let step = current, step.id == stepID, step.cardID == card.id else { return }
        if isPractice {
            guard card.ready, action == .remember || action == .again else { return }
            attempts += 1
            completed += 1
            if action == .remember && !step.hinted { correct += 1 }
            else { missed.append(card.id) }
            queue.removeFirst()
            return
        }
        guard card.scheduled else { return }
        if action == .deferCard {
            card.isDraft = true
            queue.removeAll { $0.cardID == card.id }
            targetIDs?.removeAll { $0 == card.id }
            enforceSpacing()
            return
        }
        guard (step.stage == .preview) == (action == .seen) else { return }
        var events = card.records
        let success = action == .remember && !step.hinted
        let firstAcrossDays = step.stage == .review &&
            (card.introducedAt ?? card.lastReviewedAt ?? now) < Calendar.current.startOfDay(for: now) &&
            !events.contains { Calendar.current.isDate($0.time, inSameDayAs: now) && $0.stage != .retry }
        events.append(RecallRecord(time: now, stage: step.stage, independent: success, hinted: step.hinted,
                                   firstAcrossDays: firstAcrossDays))
        card.history = try JSONEncoder().encode(events)
        queue.removeFirst()
        recentCards = Array((recentCards + [card.id]).suffix(2))
        completed += 1
        switch step.stage {
        case .preview:
            learned += 1
            card.introducedAt = now
            card.nextReviewAt = now.addingTimeInterval(600)
        case .retry:
            break
        case .review, .first:
            attempts += 1
            if success {
                correct += 1
            } else {
                missed.append(card.id)
                if Set(queue.map(\.cardID)).count >= 2 {
                    queue.append(StudyStep(cardID: card.id, stage: .retry))
                }
            }
            FSRSEngine.apply(rating: success ? .good : .again, to: card, now: now)
        }
    }
}

@Model
final class SavedRound {
    var payload: Data
    var date: Date
    init(round: StudyRound, now: Date = Date()) throws {
        payload = try JSONEncoder().encode(round)
        date = now
    }
    func read() throws -> StudyRound {
        try JSONDecoder().decode(StudyRound.self, from: payload)
    }
}

extension ModelContext {
    /// Save the queue cursor and its effects in one transaction. Never move the UI on failure.
    func persist(_ edit: () throws -> Void) throws {
        do {
            try edit()
            try save()
        } catch {
            rollback()
            throw error
        }
    }
}

enum StudyStorage {
    static func load(_ context: ModelContext, cards: [Flashcard],
                     plan: DayPlan, now: Date = Date()) throws -> StudyRound? {
        guard let saved = try context.fetch(FetchDescriptor<SavedRound>()).first,
              Calendar.current.isDate(saved.date, inSameDayAs: now) else { return nil }
        var round = try saved.read()
        round.reconcile(with: cards, allowance: plan.fresh.count)
        return round.queue.isEmpty ? nil : round
    }

    static func store(_ round: StudyRound, in context: ModelContext, now: Date = Date()) throws {
        guard !round.isPractice else { return }
        let previous = try context.fetch(FetchDescriptor<SavedRound>())
        for old in previous { context.delete(old) }
        if !round.queue.isEmpty { context.insert(try SavedRound(round: round, now: now)) }
    }
}

struct SourceWord: Identifiable {
    let id: Int
    let value: String
    let range: Range<String.Index>
    static func tokens(in text: String) -> [SourceWord] {
        let regex = try? NSRegularExpression(pattern: #"[\p{L}\p{N}]+(?:[-‐‑’'/.][\p{L}\p{N}]+)*"#)
        return (regex?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? [])
            .enumerated().compactMap { index, match in
                guard let range = Range(match.range, in: text) else { return nil }
                return SourceWord(id: index, value: String(text[range]), range: range)
            }
    }
    static func phrase(_ text: String, from: SourceWord, through: SourceWord) -> String {
        let start = min(from.range.lowerBound, through.range.lowerBound)
        let end = max(from.range.upperBound, through.range.upperBound)
        return text[start..<end].split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

