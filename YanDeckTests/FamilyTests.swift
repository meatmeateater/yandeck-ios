import XCTest
import SwiftData
@testable import YanDeck

final class FamilyTests: XCTestCase {
    private let now = Calendar.current.startOfDay(for: Date()).addingTimeInterval(12 * 3600)
    @MainActor
    private func container() throws -> ModelContainer {
        let schema = Schema([StudySet.self, Flashcard.self, Folder.self, Tag.self, StudySession.self, SavedRound.self])
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
    }

    @MainActor
    func testFreshLimitExcludesDraftsAndHiddenDecks() throws {
        let db = try container()
        let context = db.mainContext
        try PracticeSample.insert(into: context)
        let deck = try XCTUnwrap(context.fetch(FetchDescriptor<StudySet>()).first)
        let cards = deck.sortedCards
        XCTAssertEqual(cards.count, 12)
        cards[0].isDraft = true
        cards[1].definition = ""
        cards[2].definition = "請補充解釋"
        cards[3].occlusions = [OcclusionRect(x: 0, y: 0, width: 0.1, height: 0.1),
                               OcclusionRect(x: 0, y: 0.2, width: 0.1, height: 0.1)]
        let plan = DayPlan(cards, now: now, limit: 4)
        XCTAssertEqual(plan.fresh.map(\.id), cards[4...7].map(\.id))
        XCTAssertTrue(cards[0].containsText("rom"))
        XCTAssertEqual(plan.availableNew, 8)
        deck.inToday = false
        XCTAssertEqual(DayPlan(cards, now: now, limit: 4).count, 0)
        deck.inToday = true
        XCTAssertEqual(DayPlan(cards, now: now, limit: 0).count, 0)
        for card in cards[4...] { card.introducedAt = now; card.nextReviewAt = now }
        XCTAssertEqual(DayPlan(cards, now: now, limit: 0).due.count, 8)
    }

    @MainActor
    func testDuePriorityWithBacklogAndTenCardMaximum() throws {
        let db = try container()
        try PracticeSample.insert(into: db.mainContext)
        let cards = try db.mainContext.fetch(FetchDescriptor<Flashcard>())
        for (i, card) in cards.prefix(11).enumerated() {
            card.srsRepetition = 2
            card.nextReviewAt = now.addingTimeInterval(-Double(i))
        }
        let plan = DayPlan(cards, now: now, limit: 4)
        let round = plan.makeRound()
        XCTAssertEqual(round.queue.count, 10)
        XCTAssertEqual(round.current?.cardID, cards[10].id)
        XCTAssertTrue(round.queue.allSatisfy { $0.stage == .review })
        XCTAssertEqual(cards[0].nextReviewAt, now)
    }

    @MainActor
    func testQuestionCheckpointAndNoDoubleGrading() throws {
        let db = try container()
        let context = db.mainContext
        try PracticeSample.insert(into: context)
        let deck = try XCTUnwrap(context.fetch(FetchDescriptor<StudySet>()).first)
        let cards = deck.sortedCards
        var round = DayPlan(cards, now: now, limit: 4).makeRound()
        for index in 0..<4 {
            let step = try XCTUnwrap(round.current)
            XCTAssertEqual(step.stage, .preview)
            try context.persist {
                try round.advance(.seen, stepID: step.id, card: cards[index], now: now)
                try StudyStorage.store(round, in: context, now: now)
            }
            XCTAssertEqual(cards[index].srsRepetition, 0)
            XCTAssertEqual(round.attempts, 0)
            let plan = DayPlan(cards, now: now, limit: 4)
            let restored = try StudyStorage.load(context, cards: cards, plan: plan, now: now)
            XCTAssertEqual(restored?.current?.id, round.current?.id)
            XCTAssertEqual(plan.fresh.count, 3 - index)
        }
        round.queue[0].hinted = true
        let first = try XCTUnwrap(round.current)
        try round.advance(.remember, stepID: first.id, card: cards[0], now: now)
        try round.advance(.remember, stepID: first.id, card: cards[0], now: now)
        XCTAssertEqual(round.missed, [cards[0].id])
        XCTAssertEqual(round.correct, 0)
        XCTAssertEqual(cards[0].records.count, 2)
        XCTAssertTrue(cards[0].needsWork)
        let due = cards[0].nextReviewAt
        for i in 1...3 {
            let step = try XCTUnwrap(round.current)
            try round.advance(.remember, stepID: step.id, card: cards[i], now: now)
        }
        let retry = try XCTUnwrap(round.current)
        XCTAssertEqual(retry.stage, .retry)
        try round.advance(.remember, stepID: retry.id, card: cards[0], now: now.addingTimeInterval(3))
        XCTAssertEqual(cards[0].nextReviewAt, due)
        XCTAssertEqual(round.attempts, 4)
        XCTAssertEqual(round.correct, 3)
        XCTAssertNil(round.current)
        XCTAssertEqual(DayPlan(cards, now: now, limit: 4).fresh.count, 0)
        XCTAssertEqual(DayPlan(cards, now: now.addingTimeInterval(601), limit: 4).due.count, 1)
        try context.persist { try StudyStorage.store(round, in: context, now: now) }
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<SavedRound>()), 0)
    }

    @MainActor
    func testOneWordDelayedAndNextDayMetric() throws {
        let db = try container()
        try PracticeSample.insert(into: db.mainContext)
        let all = try db.mainContext.fetch(FetchDescriptor<Flashcard>())
        let card = try XCTUnwrap(all.first)
        var round = DayPlan([card], now: now, limit: 1).makeRound()
        let preview = try XCTUnwrap(round.current)
        try round.advance(.seen, stepID: preview.id, card: card, now: now)
        XCTAssertNil(round.current)
        XCTAssertEqual(DayPlan([card], now: now, limit: 4).count, 0)
        let tomorrow = now.addingTimeInterval(86400)
        for index in 0..<2 {
            let moment = tomorrow.addingTimeInterval(Double(index) * 610)
            var review = DayPlan([card], now: moment, limit: 0).makeRound()
            let step = try XCTUnwrap(review.current)
            try review.advance(.again, stepID: step.id, card: card, now: moment)
            XCTAssertNil(review.current)
        }
        XCTAssertEqual(card.records.map(\.firstAcrossDays), [false, true, false])
    }

    @MainActor
    func testResumeReconcilesDeletedExcludedOrDraftCardsAndNewLimit() throws {
        let db = try container()
        try PracticeSample.insert(into: db.mainContext)
        let deck = try XCTUnwrap(db.mainContext.fetch(FetchDescriptor<StudySet>()).first)
        let cards = deck.sortedCards
        var round = DayPlan(cards, now: now, limit: 4).makeRound()
        let step = try XCTUnwrap(round.current)
        try round.advance(.deferCard, stepID: step.id, card: cards[0], now: now)
        XCTAssertTrue(cards[0].isDraft)
        XCTAssertTrue(cards[0].records.isEmpty)
        cards[1].isDraft = true
        round.reconcile(with: cards, allowance: 1)
        XCTAssertEqual(Set(round.queue.map(\.cardID)), [cards[2].id])
        XCTAssertEqual(round.queue.map(\.stage), [.preview])
        XCTAssertEqual(round.targetIDs, [cards[2].id])
        deck.inToday = false
        round.reconcile(with: cards, allowance: 4)
        XCTAssertNil(round.current)
    }

    func testLectureSelectionRetainsShortTermsAndPhrases() throws {
        let text = "ROM · C5-C6\nrange of   motion   T4   A/B"
        let words = SourceWord.tokens(in: text)
        XCTAssertEqual(words.map(\.value), ["ROM", "C5-C6", "range", "of", "motion", "T4", "A/B"])
        XCTAssertEqual(SourceWord.phrase(text, from: words[4], through: words[2]), "range of motion")
    }

    func testPasteRoundTripSkipsInvalidAndNeverSharesNotes() {
        let card = Flashcard(term: "ROM", definition: "關節活動度", notes: "私人筆記")
        let draft = Flashcard(term: "draft", definition: "待確認")
        draft.isDraft = true
        let text = VocabularyList.share([card, draft])
        XCTAssertEqual(text, "ROM\t關節活動度")
        let preview = VocabularyList(text: text + "\nrom\t關節活動度\nROM\t另一義\n\t缺少英文\n只有一欄", existing: [card])
        XCTAssertEqual(preview.items.count, 1)
        XCTAssertEqual(preview.differentMeanings, 1)
        XCTAssertEqual(preview.invalid, 2)
        XCTAssertEqual(preview.duplicates, 2)
        let csv = VocabularyList(text: "Term,Definition,Notes\r\n\"one, two\",\"詞\n義\",\"a\"\"b\"", existing: [])
        XCTAssertEqual(csv.items.first?.definition, "詞\n義")
        XCTAssertEqual(csv.items.first?.notes, "a\"b")
    }


    @MainActor
    func testLegacyAndFamilyBackupsStaySeparate() throws {
        let db = try container()
        let context = db.mainContext
        try PracticeSample.insert(into: context)
        let original = try XCTUnwrap(context.fetch(FetchDescriptor<StudySet>()).first)
        let first = try XCTUnwrap(original.sortedCards.first)
        first.isStarred = true
        first.source = "講義 p.35"
        first.notes = "私人"
        var round = DayPlan(original.sortedCards, now: now, limit: 4).makeRound()
        let step = try XCTUnwrap(round.current)
        try round.advance(.seen, stepID: step.id, card: first, now: now)
        original.sortedCards[1].isDraft = true
        try context.save()
        let data = try DeckPackageCodec.exportPackage(studySet: original)
        let second = try DeckPackageCodec.importPackage(data, into: context)
        XCTAssertFalse(second.inToday)
        XCTAssertTrue(original.inToday)
        XCTAssertEqual(second.folder?.name, "肌動學")
        XCTAssertTrue(second.sortedCards[1].isDraft)
        let copy = try XCTUnwrap(second.sortedCards.first)
        XCTAssertEqual(copy.records.count, 1)
        XCTAssertEqual(DayPlan([first, copy], now: now, limit: 4).introduced, 1)
        XCTAssertEqual(copy.abbreviation, "ROM")
        XCTAssertEqual(copy.source, first.source)
        XCTAssertTrue(copy.isStarred)
        XCTAssertNotEqual(copy.id, first.id)
        let json = try (data as NSData).decompressed(using: .zlib) as Data
        var archive = try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
        archive["formatVersion"] = 1
        archive["course"] = nil
        let cards = try XCTUnwrap(archive["cards"] as? [[String: Any]])
        archive["cards"] = cards.map { entry in
            entry.filter { !["history", "source", "introducedAt", "isDraft", "abbreviation"].contains($0.key) }
        }
        let legacy = try JSONSerialization.data(withJSONObject: archive)
        let imported = try DeckPackageCodec.importPackage(legacy, into: context)
        XCTAssertEqual(imported.cards.count, 12)
        XCTAssertEqual(imported.sortedCards[0].notes, first.notes)
        XCTAssertTrue(imported.sortedCards[0].records.isEmpty)
        XCTAssertFalse(imported.inToday)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<StudySet>()), 3)
        archive["formatVersion"] = 3
        XCTAssertThrowsError(try DeckPackageCodec.importPackage(JSONSerialization.data(withJSONObject: archive), into: context))
        first.frontImageFile = "missing-\(UUID()).jpg"
        XCTAssertThrowsError(try DeckPackageCodec.exportPackage(studySet: original))
    }

    @MainActor
    func testRollbackDoesNotSkipTheCurrentQuestion() throws {
        let db = try container()
        let context = db.mainContext
        try PracticeSample.insert(into: context)
        let cards = try context.fetch(FetchDescriptor<Flashcard>())
        let plan = DayPlan(cards, now: now, limit: 4)
        var round = plan.makeRound()
        try context.persist { try StudyStorage.store(round, in: context, now: now) }
        let step = try XCTUnwrap(round.current)
        let card = try XCTUnwrap(cards.first { $0.id == step.cardID })
        XCTAssertThrowsError(try context.persist {
            try round.advance(.seen, stepID: step.id, card: card, now: now)
            try StudyStorage.store(round, in: context, now: now)
            throw CocoaError(.fileWriteOutOfSpace)
        })
        XCTAssertTrue(card.records.isEmpty)
        XCTAssertNil(card.introducedAt)
        XCTAssertEqual(try StudyStorage.load(context, cards: cards, plan: plan, now: now)?.current?.id, step.id)
        XCTAssertNil(try StudyStorage.load(context, cards: cards, plan: plan, now: now.addingTimeInterval(86400)))
    }

    @MainActor
    func testChoiceRepeatSingleWrongWordUntilPassAndRestore() throws {
        let db = try container()
        let context = db.mainContext
        try PracticeSample.insert(into: context)
        let deck = try XCTUnwrap(context.fetch(FetchDescriptor<StudySet>()).first)
        let cards = deck.sortedCards
        var run = ChoiceRun(targets: Array(cards.prefix(3)), pool: cards)
        let first = try XCTUnwrap(run.current)
        let card = try XCTUnwrap(cards.first { $0.id == first.cardID })
        let due = card.nextReviewAt
        let wrong = try XCTUnwrap(first.options.first { $0.id != first.correctOptionID })
        try run.choose(wrong.id, questionID: first.id, context: context)
        try run.choose(first.correctOptionID, questionID: first.id, context: context)
        XCTAssertEqual(card.choiceAttempts, 1)
        XCTAssertTrue(card.choicePending)
        run.advance()
        while let q = run.current {
            try run.choose(q.correctOptionID, questionID: q.id, context: context)
            run.advance()
        }
        XCTAssertEqual(run.firstScore, 2)
        for i in 2...4 {
            run.retry()
            let q = try XCTUnwrap(run.current)
            XCTAssertEqual(run.round, i)
            XCTAssertEqual(run.questions.count, 1)
            XCTAssertEqual(q.options.count, 4)
            XCTAssertEqual(q.cardID, card.id)
            try run.choose(try XCTUnwrap(q.options.first { $0.id != q.correctOptionID }).id,
                           questionID: q.id, context: context)
            run.advance()
            XCTAssertFalse(run.passed)
        }
        let backup = try DeckPackageCodec.exportPackage(studySet: deck)
        let copy = try DeckPackageCodec.importPackage(backup, into: context)
        XCTAssertEqual(copy.cards.first(where: \.choicePending)?.choiceMisses, 4)
        run.retry()
        let last = try XCTUnwrap(run.current)
        try run.choose(last.correctOptionID, questionID: last.id, context: context)
        run.advance()
        XCTAssertTrue(run.passed)
        XCTAssertEqual(run.firstScore, 2)
        XCTAssertEqual(card.choiceMisses, 4)
        XCTAssertEqual(card.choiceAttempts, 5)
        XCTAssertFalse(card.choicePending)
        XCTAssertEqual(card.nextReviewAt, due)
        XCTAssertNil(card.history)
        XCTAssertNil(card.introducedAt)
    }

    @MainActor
    func testChoiceFilteringAndImages() throws {
        let a = Flashcard(term: "ROM", definition: "活動度", frontImageFile: "prompt.jpg", backImageFile: "answer.jpg")
        let b = Flashcard(term: "rom", definition: "唯讀記憶體")
        let c = Flashcard(term: "range", definition: " 活動度 ")
        let d = Flashcard(term: "muscle", definition: "肌肉")
        let e = Flashcard(term: "bone", definition: "骨")
        e.isDraft = true
        let cards = [a,b,c,d,e]
        let run = ChoiceRun(targets: [a,e], pool: cards)
        let q = try XCTUnwrap(run.current)
        XCTAssertEqual(run.tested, 1)
        XCTAssertEqual(Set(q.options.map(\.text)), ["活動度","肌肉"])
        XCTAssertEqual(q.promptImageFile, a.frontImageFile)
        XCTAssertEqual(q.options.first { $0.id == q.correctOptionID }?.imageFile, a.backImageFile)
        XCTAssertNil(ChoiceRun(targets: [a], pool: [a,b,c,e]).current)
        XCTAssertFalse(ChoiceRun(targets: [a], pool: [a]).passed)
    }

    @MainActor
    func testExtraReviewDoesNotReplacePendingRoundOrUpdateSchedule() throws {
        let db = try container()
        let context = db.mainContext
        try PracticeSample.insert(into: context)
        let cards = try context.fetch(FetchDescriptor<Flashcard>())
        let plan = DayPlan(cards, limit: 4)
        let pending = plan.makeRound()
        try context.persist { try StudyStorage.store(pending, in: context) }
        let card = try XCTUnwrap(cards.first)
        let due = card.nextReviewAt
        for _ in 0..<3 {
            var practice = StudyRound.practice([card])
            let q = try XCTUnwrap(practice.current)
            try practice.advance(.again, stepID: q.id, card: card, now: now)
            try StudyStorage.store(practice, in: context)
            XCTAssertEqual(practice.missed, [card.id])
            XCTAssertNil(practice.current)
        }
        XCTAssertEqual(try StudyStorage.load(context, cards: cards, plan: plan)?.id, pending.id)
        XCTAssertEqual(card.nextReviewAt, due)
        XCTAssertTrue(card.records.isEmpty)
        XCTAssertEqual(DayPlan(cards, limit: 4).fresh.count, 4)
    }

    @MainActor
    func testOriginalPacksStayIsolatedAndImportOnce() throws {
        let db = try container()
        let context = db.mainContext
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = MediaStore(baseDirectory: tmp)
        let key = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: key))
        defer {
            try? FileManager.default.removeItem(at: tmp)
            defaults.removePersistentDomain(forName: key)
        }
        try PracticeSample.insert(into: context)
        try OriginalLibrary.install(context, store: store, defaults: defaults)
        let decks = try context.fetch(FetchDescriptor<StudySet>()).filter { $0.catalogID != nil }
        XCTAssertEqual(decks.count, 9)
        XCTAssertTrue(decks.allSatisfy { !$0.inToday })
        XCTAssertEqual(decks.flatMap(\.cards).count, 332)
        let images = decks.flatMap(\.cards).compactMap(\.frontImageFile)
        XCTAssertEqual(images.count, 6)
        XCTAssertTrue(images.allSatisfy { store.loadImage(fileName: $0) != nil })
        let renamed = try XCTUnwrap(decks.first)
        renamed.title = "課堂單字"
        try context.save()
        try OriginalLibrary.install(context, store: store, defaults: defaults)
        try OriginalLibrary.install(context, restore: true, store: store, defaults: defaults)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<StudySet>()), 10)
        XCTAssertEqual(renamed.title, "課堂單字")
        XCTAssertEqual(DayPlan(try context.fetch(FetchDescriptor<Flashcard>()), limit: 50).availableNew, 12)
    }
}
