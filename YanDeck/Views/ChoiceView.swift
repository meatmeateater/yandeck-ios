import SwiftUI
import TipKit
import SwiftData

struct PracticeButtons: View {
    let targets: [Flashcard]
    let pool: [Flashcard]
    var reviewTitle: LocalizedStringKey = "再複習"
    @State private var quiz: ChoiceRun?
    @State private var practice: StudyRound?
    var body: some View {
        HStack(spacing: 10) {
            Button { practice = .practice(targets) } label: {
                Label(reviewTitle, systemImage: "arrow.clockwise")
            }.buttonStyle(FillButton(quiet: true)).accessibilityIdentifier("practice")
            Button { quiz = ChoiceRun(targets: targets, pool: pool) } label: {
                Label("選擇題", systemImage: "checklist")
            }.buttonStyle(FillButton(quiet: true)).accessibilityIdentifier("quiz")
        }.disabled(targets.isEmpty)
            .fullScreenCover(item: $quiz) { ChoiceView(run: $0) }
            .fullScreenCover(item: $practice) { RoundView(round: $0, cards: pool) }
    }
}

struct ChoiceView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State var run: ChoiceRun
    @State private var issue: String?

    var body: some View {
        NavigationStack {
            Group {
                if let q = run.current, let card = run.targets.first(where: { $0.id == q.cardID }) {
                    question(q, card).id(q.id)
                } else if run.tested == 0 {
                    ContentUnavailableView("還缺不同的選項", systemImage: "list.bullet.rectangle",
                        description: Text("請在學習集加入至少兩張已確認、單字和解釋都不同的卡。只有背面圖片的卡請先補上文字解釋。"))
                } else {
                    result
                }
            }
            .background(Paper.page.ignoresSafeArea())
            .navigationTitle("選擇題 · 第 \(run.round) 輪")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("關閉") { dismiss() }.accessibilityIdentifier("closeQuiz")
                }
            }.issueAlert($issue)
        }.tint(Paper.tint).onDisappear { SpeechService.shared.stop() }
    }

    private func question(_ q: MultipleChoiceQuestion, _ card: Flashcard) -> some View {
        let answered = run.selection != nil
        let right = run.selection == q.correctOptionID
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(run.round == 1 ? String(localized: "選出正確的意思", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "錯題重考", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)).font(.headline)
                    Spacer()
                    Text("\(run.index + 1) / \(run.questions.count)").monospacedDigit().foregroundStyle(.secondary)
                }
                ProgressView(value: Double(run.index + (answered ? 1 : 0)), total: Double(run.questions.count))
                if run.targets.count > run.tested && run.index == 0 && run.round == 1 {
                    Text("略過 \(run.targets.count - run.tested) 張缺少文字答案或相異選項的卡。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                VStack(spacing: 8) {
                    HStack {
                        Text(card.studySet?.title ?? "").font(.caption.bold()).lineLimit(2).foregroundStyle(Paper.tint)
                        Spacer()
                        if !card.term.isEmpty {
                            SpeakButtons(text: card.term, language: card.studySet?.frontLang ?? "en-US")
                        }
                        StarButton(card: card)
                    }
                    if let image = MediaStore.shared.loadImage(fileName: q.promptImageFile) {
                        OccludedImageView(image: image, occlusions: card.occlusions, revealAll: answered)
                            .frame(height: 158).allowsHitTesting(false)
                            .accessibilityElement(children: .ignore).accessibilityLabel("題目圖片")
                            .accessibilityIdentifier("quizImage")
                    }
                    if !q.promptText.isEmpty {
                        Text(q.promptText).font(.title2.bold()).foregroundStyle(Paper.ink)
                            .multilineTextAlignment(.center).padding(.bottom, 10)
                            .accessibilityIdentifier("quizTerm")
                    }
                }.paperCard(14)
                ForEach(Array(q.options.enumerated()), id: \.element.id) { index, item in
                    option(item, index: index, q: q)
                }
                if answered {
                    if let image = MediaStore.shared.loadImage(fileName: card.backImageFile) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 190)
                            .accessibilityLabel("答案圖片").accessibilityIdentifier("answerImage")
                    }
                    if !card.notes.clean.isEmpty { Text(card.notes).font(.callout).foregroundStyle(.secondary) }
                }
            }.pageWidth().padding(.vertical)
        }.safeAreaInset(edge: .bottom) {
            if answered {
                VStack(alignment: .leading, spacing: 10) {
                    Label(right ? String(localized: "答對了", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "已記下錯題，下一輪再考", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale), systemImage: right ? "checkmark.circle.fill" : "arrow.clockwise.circle.fill")
                        .font(.headline).foregroundStyle(right ? Paper.mint : Paper.tint)
                    if !right { Text(card.choiceAnswer).font(.callout).lineLimit(2) }
                    Button(run.index + 1 == run.questions.count ? String(localized: "看本輪結果", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "下一題", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)) {
                        SpeechService.shared.stop()
                        run.advance()
                        if run.current == nil && run.round == 1 && !run.missed.isEmpty {
                            Task { await MissedCardsTip.missedRound.donate() }
                        }
                    }.buttonStyle(FillButton()).accessibilityIdentifier("nextChoice")
                }.pageWidth().padding(.vertical, 10).background(.regularMaterial)
            }
        }
    }

    private func option(_ item: MultipleChoiceOption, index: Int, q: MultipleChoiceQuestion) -> some View {
        let correct = run.selection != nil && item.id == q.correctOptionID
        let wrong = !correct && item.id == run.selection
        let ink = correct ? Paper.mint : wrong ? Paper.tint : Paper.ink
        return Button {
            do { try run.choose(item.id, questionID: q.id, context: context) }
            catch { issue = error.localizedDescription }
        } label: {
            HStack(spacing: 12) {
                Text(["A", "B", "C", "D"][index]).font(.subheadline.bold())
                    .frame(width: 30, height: 30).background(ink.opacity(0.09), in: Circle())
                Text(item.text).font(.body.weight(.medium)).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if wrong || correct {
                    Image(systemName: correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .accessibilityLabel(correct ? String(localized: "正確答案", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "答錯", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale))
                }
            }.foregroundStyle(ink).padding(14).background(Paper.sheet, in: .rect(cornerRadius: 18))
                .overlay { RoundedRectangle(cornerRadius: 18).stroke(ink.opacity(correct || wrong ? 0.9 : 0.08), lineWidth: 2) }
        }.buttonStyle(.plain).disabled(run.selection != nil)
            .accessibilityIdentifier("option.\(item.text)")
    }

    private var result: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: run.passed ? "checkmark.seal.fill" : "arrow.triangle.2.circlepath")
                    .font(.system(size: 56)).foregroundStyle(run.passed ? Paper.mint : Paper.tint).padding(.top, 18)
                Text(run.passed ? String(localized: "全部答對了", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "還有 \(run.missed.count) 題再練", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale))
                    .font(.title.bold()).accessibilityIdentifier(run.passed ? "quizPassed" : "quizMissed")
                VStack(spacing: 12) {
                    LabeledContent(String(localized: "第一輪答對", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale), value: "\(run.firstScore ?? 0) / \(run.tested)")
                    if run.round > 1 {
                        Divider()
                        LabeledContent(String(localized: "第 \(run.round) 輪答對", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale), value: "\(run.score) / \(run.questions.count)")
                    }
                }.font(.headline).paperCard()
                if run.tested < run.targets.count {
                    Text("另有 \(run.targets.count - run.tested) 張缺少文字答案或相異選項，未列入成績。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if run.passed {
                    Button("再考全部") { run = ChoiceRun(targets: run.targets, pool: run.pool) }
                        .buttonStyle(FillButton()).accessibilityIdentifier("quizAgain")
                } else {
                    Button("只重考錯題 · \(run.missed.count) 題") { run.retry() }
                        .buttonStyle(FillButton()).accessibilityIdentifier("retryQuiz")
                    Text("已儲存到學習集的「錯題」，答對後移出。").font(.footnote).foregroundStyle(.secondary)
                    ForEach(run.wrongCards) { card in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(card.displayTerm).font(.headline)
                            Text(card.choiceAnswer).foregroundStyle(.secondary)
                        }.paperCard()
                    }
                }
                Button("完成") { dismiss() }.frame(minHeight: 44)
            }.pageWidth().padding(.vertical)
        }
    }
}
