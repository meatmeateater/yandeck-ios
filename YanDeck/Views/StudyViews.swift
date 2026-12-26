import SwiftUI
import SwiftData

private func stopSound() {
    SpeechService.shared.stop()
    AudioRecorderService.shared.stopPlayback()
}

private struct StudyFace: View {
    let card: Flashcard
    let answer: Bool
    var formal = false
    var preview = false
    var flip: () -> Void

    private var wording: String {
        if !answer { return card.term }
        return card.definition.clean.isEmpty ? card.occlusions.map(\.label).joined(separator: " · ") : card.definition
    }
    private var language: String {
        answer ? card.studySet?.backLang ?? "zh-TW" : card.studySet?.frontLang ?? "en-US"
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                Text(preview ? String(localized: "新詞", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : answer ? String(localized: "解釋", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "單字", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale))
                    .font(.subheadline.bold()).foregroundStyle(Paper.tint)
                Spacer()
                SpeakButtons(text: preview ? card.term : wording, language: preview ? card.studySet?.frontLang ?? "en-US" : language)
                if let file = card.customAudioFile, (!formal || answer) {
                    Button { SpeechService.shared.stop(); AudioRecorderService.shared.play(fileName: file) } label: {
                        Image(systemName: "waveform").frame(width: 42, height: 44)
                    }.accessibilityLabel("播放原錄音")
                }
                StarButton(card: card)
            }
            Group {
                VStack(spacing: 18) {
                    if answer && formal && !card.term.isEmpty {
                        Text(card.term).font(preview ? .title.bold() : .headline)
                            .foregroundStyle(preview ? Paper.ink : Color.secondary)
                        Divider().frame(maxWidth: 100)
                    }
                    if (!answer || preview || card.backImageFile == nil || !card.occlusions.isEmpty),
                       let image = MediaStore.shared.loadImage(fileName: card.frontImageFile) {
                        OccludedImageView(image: image, occlusions: card.occlusions, revealAll: answer)
                            .frame(height: 195).allowsHitTesting(false)
                    }
                    if !wording.isEmpty {
                        Text(wording).font(.system(size: wording.count > 40 ? 22 : 30, weight: .semibold, design: .rounded))
                            .foregroundStyle(answer ? Paper.tint : Paper.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if answer {
                        if !card.abbreviation.isEmpty {
                            Text(card.abbreviation).font(.headline.monospaced()).foregroundStyle(Paper.violet)
                        }
                        if let image = MediaStore.shared.loadImage(fileName: card.backImageFile) {
                            Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 190)
                        }
                        if !card.notes.isEmpty { Text(card.notes).font(.body).foregroundStyle(Paper.ink) }
                        if !card.source.isEmpty { Text(card.source).font(.footnote).foregroundStyle(.secondary) }
                    }
                }.multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 224)
                    .contentShape(Rectangle())
            }
            .onTapGesture(perform: flip)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { flip() }
            .accessibilityIdentifier("face")
                .accessibilityHint(formal ? (answer ? "" : String(localized: "點一下看答案", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)) : String(localized: "點一下翻面", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale))
            if !formal || !answer {
                Text(formal ? String(localized: "先說出意思，再點卡片看答案", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "點一下翻面", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale))
                    .font(.footnote).foregroundStyle(.secondary).padding(.bottom, 8).onTapGesture(perform: flip)
            }
        }.paperCard(20)
    }
}

struct BrowserView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var stack: [Flashcard]
    @State private var index = 0
    @State private var flipped = false
    @State private var reverse = false
    @State private var shuffled = false
    @GestureState private var drag: CGFloat = 0
    let cards: [Flashcard]
    init(cards: [Flashcard]) {
        self.cards = cards
        _stack = State(initialValue: cards)
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    ProgressView(value: Double(index + 1), total: Double(max(stack.count, 1))).tint(Paper.tint)
                    if stack.indices.contains(index) {
                        let card = stack[index]
                        StudyFace(card: card, answer: flipped != reverse) {
                            withAnimation(.easeInOut(duration: 0.19)) { flipped.toggle() }
                            stopSound()
                        }
                        .id("\(card.id)-\(flipped)")
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                        .offset(x: drag * 0.35)
                        .rotationEffect(.degrees(Double(drag) / 55))
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 18)
                                .updating($drag) { value, state, _ in
                                    if abs(value.translation.width) > abs(value.translation.height) {
                                        state = value.translation.width
                                    }
                                }.onEnded { value in
                                    let x = value.translation.width
                                    if abs(x) > max(50, abs(value.translation.height)) { move(x < 0 ? 1 : -1) }
                                }
                        )
                    }
                    HStack {
                        Button { move(-1) } label: {
                            Image(systemName: "arrow.left").frame(width: 54, height: 54).background(Paper.sheet, in: Circle())
                        }.disabled(index == 0).accessibilityLabel("上一張")
                        Spacer()
                        Text("\(index + 1) / \(stack.count)").monospacedDigit().foregroundStyle(Paper.ink)
                            .accessibilityIdentifier("position")
                        Spacer()
                        Button { move(1) } label: {
                            Image(systemName: index == stack.count - 1 ? "arrow.counterclockwise" : "arrow.right")
                                .frame(width: 54, height: 54).background(Paper.sheet, in: Circle())
                        }.accessibilityLabel(index == stack.count - 1 ? String(localized: "從頭再看", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "下一張", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale))
                    }.font(.title3.bold())
                    HStack {
                        Button { shuffled.toggle(); stack = shuffled ? cards.shuffled() : cards; move(-index) } label: {
                            Label("隨機", systemImage: "shuffle")
                        }.foregroundStyle(shuffled ? Paper.tint : Color.secondary)
                        Spacer()
                        Button { reverse.toggle(); flipped = false; stopSound() } label: {
                            Label(reverse ? String(localized: "先看解釋", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "先看單字", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale), systemImage: "arrow.left.arrow.right")
                        }
                    }.font(.callout.bold()).paperCard()
                    Text("左滑下一張，右滑上一張。自由翻卡不計分。").font(.footnote).foregroundStyle(.secondary)
                }.pageWidth().padding(.vertical)
            }.background(Paper.page).navigationTitle("單字卡").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("完成") { dismiss() }.accessibilityIdentifier("closeBrowse") }
        }.tint(Paper.tint).onDisappear { stopSound() }
    }
    private func move(_ offset: Int) {
        guard index + offset >= 0 else { return }
        stopSound()
        withAnimation(.easeOut(duration: 0.17)) {
            index = index + offset >= stack.count ? 0 : index + offset
            flipped = false
        }
    }
}

struct RoundView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State var round: StudyRound
    let cards: [Flashcard]
    @State private var issue: String?
    @State private var rest = false
    @State private var seconds = 0
    @State private var checkDraft = false
    @State private var quiz: ChoiceRun?

    private var roundCards: [Flashcard] {
        let ids = Set(round.targetIDs ?? [])
        return cards.filter { $0.ready && ids.contains($0.id) }
    }
    private var quizPool: [Flashcard] {
        let sets = Set(roundCards.compactMap { $0.studySet?.id })
        return cards.filter { $0.studySet.map { sets.contains($0.id) } == true }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let step = round.current, let card = cards.first(where: { $0.id == step.cardID }) {
                    question(step, card).id(step.id)
                } else { result }
            }
            .background(Paper.page.ignoresSafeArea())
            .navigationTitle(round.current == nil ? String(localized: "本輪結果", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : round.isPractice ? String(localized: "自由複習", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "今日複習", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(round.current == nil ? String(localized: "完成", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : round.isPractice ? String(localized: "結束", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "暫停", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)) { dismiss() }.accessibilityIdentifier("pause")
                }
                if round.current != nil && !round.isPractice {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button("這題有誤，退回待確認", systemImage: "square.and.pencil") { checkDraft = true }
                        } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("管理題目")
                    }
                }
            }
            .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
                if phase == .active && !rest { seconds += 1 }
            }
            .alert("已經練了五分鐘", isPresented: $rest) {
                Button("先收工") { dismiss() }
                Button("繼續練") { seconds = 0 }
            } message: { Text(round.isPractice ? String(localized: "自由複習不改變今日進度。", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "已保存進度，今天隨時可以接著練。", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)) }
            .alert("移到待確認？", isPresented: $checkDraft) {
                Button("取消", role: .cancel) {}
                Button("移出本輪") {
                    if let step = round.current, let card = cards.first(where: { $0.id == step.cardID }) {
                        grade(.deferCard, step, card)
                    }
                }
            } message: { Text("修正並確認後才會再出題。") }
            .issueAlert($issue)
        }.tint(Paper.tint).onDisappear { stopSound() }
            .fullScreenCover(item: $quiz) { ChoiceView(run: $0) }
    }

    private func question(_ step: StudyStep, _ card: Flashcard) -> some View {
        let preview = step.stage == .preview
        let revealed = preview || step.revealed
        let label = preview ? String(localized: "第一次看", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : step.stage == .retry ? String(localized: "再練一次", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "自己回想", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if round.isPractice {
                    Text("自由複習不影響今日進度與下次複習日期。").font(.footnote).foregroundStyle(.secondary)
                }
                HStack {
                    Text(label).font(.headline).foregroundStyle(Paper.tint)
                    Spacer()
                    Text("第 \(round.completed + 1) / \(round.completed + round.queue.count) 步")
                        .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                }
                ProgressView(value: Double(round.completed), total: Double(round.completed + round.queue.count))
                if let deck = card.studySet { Text(deck.title).font(.subheadline).foregroundStyle(.secondary) }
                StudyFace(card: card, answer: revealed, formal: true, preview: preview) {
                    if !revealed { reveal(step, hint: false) }
                }
                if preview {
                    Text("先讀一遍，這一步不計分。").font(.callout).foregroundStyle(.secondary)
                } else if step.hinted {
                    Text("已看提示，這次會列入再練。").font(.callout.bold()).foregroundStyle(Paper.tint)
                } else if step.stage == .retry {
                    Text("補答不會改寫第一次的結果。").font(.footnote).foregroundStyle(.secondary)
                }
                if revealed, let root = MedicalMorphologyAnalyzer.analyze(card.term)?.formattedSummary, !root.isEmpty {
                    DisclosureGroup("字根參考") { Text(root).padding(.top, 8) }.font(.subheadline).paperCard(14)
                }
            }.pageWidth().padding(.vertical)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                if preview {
                    Button("看過了") { grade(.seen, step, card) }.buttonStyle(FillButton()).accessibilityIdentifier("seen")
                } else if !revealed {
                    Button("想不起來，給我提示") { reveal(step, hint: true) }.frame(minHeight: 42).accessibilityIdentifier("hint")
                    Button("看答案") { reveal(step, hint: false) }.buttonStyle(FillButton()).accessibilityIdentifier("reveal")
                } else {
                    HStack {
                        Button("需要再練") { grade(.again, step, card) }
                            .buttonStyle(FillButton(quiet: !step.hinted)).accessibilityIdentifier("again")
                        if !step.hinted {
                            Button("自己想起") { grade(.remember, step, card) }
                                .buttonStyle(FillButton()).accessibilityIdentifier("remember")
                        }
                    }
                }
            }.pageWidth().padding(.vertical, 10).background(.regularMaterial)
        }
    }

    private var result: some View {
        ScrollView {
            VStack(spacing: 18) {
                WordArt()
                Text("這輪完成了").font(.title.bold()).accessibilityIdentifier("finished")
                VStack(spacing: 14) {
                    LabeledContent(String(localized: "首次自己想起", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale), value: round.attempts == 0 ? String(localized: "尚未回想", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : "\(round.correct) / \(round.attempts)")
                    Divider()
                    LabeledContent(String(localized: "需要再練", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale), value: String(localized: "\(round.missed.count) 張", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale))
                    if !round.isPractice { LabeledContent(String(localized: "認識新詞", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale), value: String(localized: "\(round.learned) 張", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)) }
                }.font(.headline).paperCard()
                if round.learned > 0 && round.learned < 3 {
                    Text("新詞會稍後再問，先讓記憶隔一段時間。").font(.subheadline).foregroundStyle(.secondary)
                }
                if !roundCards.isEmpty {
                    Button("用選擇題驗收本輪") { quiz = ChoiceRun(targets: roundCards, pool: quizPool) }
                        .buttonStyle(FillButton()).accessibilityIdentifier("roundQuiz")
                    Button("再複習這一輪") {
                        round = .practice(roundCards)
                        seconds = 0
                    }.buttonStyle(FillButton(quiet: true)).accessibilityIdentifier("repeatRound")
                }
                Button(round.isPractice ? String(localized: "結束加練", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "回到今日", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)) { dismiss() }.frame(minHeight: 44).accessibilityIdentifier("finish")
                if !round.missed.isEmpty {
                    Text("需要再練的詞").font(.title3.bold()).frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(cards.filter { round.missed.contains($0.id) }) { WordRow(card: $0) }
                }
            }.pageWidth().padding(.vertical)
        }
    }

    private func reveal(_ step: StudyStep, hint: Bool) {
        guard round.current?.id == step.id, round.current?.revealed == false else { return }
        var next = round
        next.queue[0].hinted = hint
        next.queue[0].revealed = true
        do {
            if !next.isPractice { try context.persist { try StudyStorage.store(next, in: context) } }
            round = next
        } catch { issue = error.localizedDescription }
    }

    private func grade(_ action: StudyRound.Action, _ step: StudyStep, _ card: Flashcard) {
        guard round.current?.id == step.id else { return }
        var next = round
        do {
            if next.isPractice {
                try next.advance(action, stepID: step.id, card: card, now: Date())
            } else {
                try context.persist {
                    try next.advance(action, stepID: step.id, card: card, now: Date())
                    try StudyStorage.store(next, in: context)
                }
            }
            stopSound()
            round = next
            if seconds >= 300 && next.current != nil { rest = true }
        } catch { issue = error.localizedDescription }
    }
}
