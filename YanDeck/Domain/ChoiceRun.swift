import Foundation
import SwiftData

extension Flashcard {
    var choiceAnswer: String {
        definition.clean.isEmpty ? occlusions.map(\.label).filter { !$0.clean.isEmpty }.joined(separator: "、") : definition.clean
    }

    var canQuiz: Bool { ready && !choiceAnswer.isEmpty }

    var choiceSnapshot: CardSnapshot {
        CardSnapshot(id: id, term: term, definition: choiceAnswer, frontImageFile: frontImageFile,
                     backImageFile: backImageFile)
    }
}

/// Keep the full pool for distractors even when the learner has only one missed word left.
struct ChoiceRun: Identifiable {
    let id = UUID()
    let targets: [Flashcard]
    let pool: [Flashcard]
    private(set) var questions: [MultipleChoiceQuestion] = []
    private(set) var round = 1
    private(set) var index = 0
    private(set) var selection: UUID?
    private(set) var missed: [UUID] = []
    private(set) var firstScore: Int?
    private(set) var tested = 0

    init(targets: [Flashcard], pool: [Flashcard]) {
        self.targets = targets.filter(\.ready)
        self.pool = pool.filter(\.canQuiz)
        questions = Self.makeQuestions(self.targets, from: self.pool)
        tested = questions.count
    }

    private static func makeQuestions(_ targets: [Flashcard], from pool: [Flashcard]) -> [MultipleChoiceQuestion] {
        let snapshots = pool.map(\.choiceSnapshot)
        let meanings = Dictionary(grouping: snapshots.filter { !$0.trimmedTerm.isEmpty }, by: { $0.term.wordKey })
            .mapValues { Set($0.map { $0.definition.wordKey }) }
        // Normalize once, then sample up to three distinct answers. Exclude every
        // accepted meaning of a repeated prompt, including another card's synonym.
        let unique = Dictionary(grouping: snapshots, by: { $0.definition.wordKey })
            .compactMapValues { $0.first }
        let keys = Array(unique.keys)
        return targets.filter(\.canQuiz).shuffled().compactMap { card in
            let target = card.choiceSnapshot
            var excluded = meanings[target.term.wordKey] ?? []
            excluded.insert(target.definition.wordKey)
            var distractors: [CardSnapshot] = []
            func consider(_ key: String) {
                guard excluded.insert(key).inserted, let candidate = unique[key],
                      target.frontImageFile == nil || !target.trimmedTerm.isEmpty ||
                      target.frontImageFile != candidate.frontImageFile else { return }
                distractors.append(candidate)
            }
            for _ in 0..<12 {
                guard distractors.count < 3, let key = keys.randomElement() else { break }
                consider(key)
            }
            if distractors.count < 3 {
                for key in keys {
                    if distractors.count == 3 { break }
                    consider(key)
                }
            }
            return QuizEngine.generateMultipleChoice(targets: [target], distractorPool: [target] + distractors).first
        }
    }

    var current: MultipleChoiceQuestion? { questions.indices.contains(index) ? questions[index] : nil }
    var score: Int { questions.count - missed.count }
    var passed: Bool { tested > 0 && current == nil && missed.isEmpty }
    var wrongCards: [Flashcard] { targets.filter { missed.contains($0.id) } }

    @MainActor
    mutating func choose(_ answer: UUID, questionID: UUID, context: ModelContext) throws {
        guard let q = current, q.id == questionID, selection == nil,
              q.options.contains(where: { $0.id == answer }),
              let card = targets.first(where: { $0.id == q.cardID }) else { return }
        let wrong = q.correctOptionID != answer
        try context.persist {
            card.choiceAttempts += 1
            if wrong { card.choiceMisses += 1 }
            card.choicePending = wrong
        }
        if wrong { missed.append(card.id) }
        selection = answer
    }

    mutating func advance() {
        guard selection != nil else { return }
        selection = nil
        index += 1
        if current == nil && round == 1 { firstScore = score }
    }

    mutating func retry() {
        guard current == nil, !missed.isEmpty else { return }
        let retry = Self.makeQuestions(wrongCards, from: pool)
        guard retry.count == missed.count else { return }
        questions = retry
        index = 0
        round += 1
        missed.removeAll()
    }
}
