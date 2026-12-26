import SwiftUI
import SwiftData

struct RootTabView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var phase
    @Query(sort: \StudySet.updatedAt, order: .reverse) private var sets: [StudySet]
    @Query private var cards: [Flashcard]
    @Query private var saved: [SavedRound]
    @AppStorage(FSRSEngine.dailyNewLimitKey) private var dailyLimit = 4
    @State private var library = false
    @State private var sheet: Panel?
    @State private var activeRound: StudyRound?
    @State private var now = Date()
    @State private var issue: String?
    @State private var restore = false
    enum Panel: String, Identifiable { case add, batch, settings
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            Group {
                if library {
                    LibraryView(sets: sets, cards: cards, restore: $restore) { sheet = .batch }
                } else {
                    today
                }
            }
            .background(Paper.page.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) { bar }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
        }
        .tint(Paper.tint)
        .sheet(item: $sheet, onDismiss: { now = Date() }) { panel in
            switch panel {
            case .add: CaptureView()
            case .batch: CaptureView(batch: true)
            case .settings: StudySettings()
            }
        }
        .fullScreenCover(item: $activeRound, onDismiss: { now = Date() }) { round in
            RoundView(round: round, cards: cards)
        }
        .modifier(RestorePackage(show: $restore))
        .onChange(of: phase) { _, new in if new == .active { now = Date() } }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { now = $0 }
        .issueAlert($issue)
    }

    private var bar: some View {
        HStack(spacing: 0) {
            tab(false, "今日", "sun.max.fill")
            Button { sheet = .add } label: {
                Label("收字", systemImage: "plus").font(.headline)
                    .frame(minWidth: 100, minHeight: 48)
                    .padding(.horizontal, 6).foregroundStyle(.white)
                    .background(Color(hex: "A53B60"), in: Capsule())
            }.accessibilityIdentifier("collect")
            tab(true, "單字庫", "rectangle.stack.fill")
        }.frame(maxWidth: 700).frame(maxWidth: .infinity).padding(.vertical, 9)
            .background(.regularMaterial).overlay(alignment: .top) { Divider() }
    }

    private func tab(_ showLibrary: Bool, _ name: LocalizedStringKey, _ icon: String) -> some View {
        Button { library = showLibrary } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.title3)
                Text(name).font(.caption.bold())
            }.frame(maxWidth: .infinity, minHeight: 46)
                .foregroundStyle(library == showLibrary ? Paper.tint : .secondary)
                .contentShape(Rectangle())
        }.accessibilityAddTraits(library == showLibrary ? .isSelected : [])
            .accessibilityIdentifier(showLibrary ? "library" : "today")
    }

    private var today: some View {
        let plan = DayPlan(cards, now: now, limit: dailyLimit)
        let pending = saved.first.flatMap { saved -> StudyRound? in
            guard Calendar.current.isDate(saved.date, inSameDayAs: now),
                  var round = try? saved.read() else { return nil }
            round.reconcile(with: cards, allowance: plan.fresh.count)
            return round.current == nil ? nil : round
        }
        let drafts = cards.filter { !$0.ready }
        let results = cards.flatMap { $0.records.dropFirst($0.restoredRecordCount) }.filter {
            $0.firstAcrossDays && Calendar.current.isDate($0.time, inSameDayAs: now)
        }
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("研卡  /  \(now.formatted(.dateTime.month().day().weekday().locale(locale)))")
                            .font(.subheadline.bold()).foregroundStyle(Paper.tint)
                        Text("今日").font(.largeTitle.bold()).foregroundStyle(Paper.ink)
                    }
                    Spacer()
                    Button { sheet = .settings } label: {
                        Image(systemName: "slider.horizontal.3").font(.title3.bold())
                            .frame(width: 46, height: 46).background(Paper.sheet, in: Circle())
                    }.accessibilityLabel("複習設定").accessibilityIdentifier("settings")
                }
                if sets.isEmpty {
                    VStack(spacing: 16) {
                        WordArt().scaleEffect(1.25).padding(.vertical, 18)
                        Text("從第一個詞開始").font(.title2.bold()).foregroundStyle(Paper.ink)
                        Text("拍下講義、貼上原文，或自己輸入。\n詞卡和進度都存在這台裝置。")
                            .multilineTextAlignment(.center).foregroundStyle(.secondary).lineSpacing(4)
                        Button("收第一個詞") { sheet = .add }.buttonStyle(FillButton()).padding(.top, 10)
                        Button("貼上已整理的詞表") { sheet = .batch }.buttonStyle(FillButton(quiet: true))
                    }.padding(.vertical, 12).paperCard(22)
                    Button { restore = true } label: {
                        Label("從研卡備份還原", systemImage: "arrow.down.doc")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                } else {
                    hero(plan, pending)
                    let included = cards.filter(\.scheduled)
                    let studied = included.filter { card in
                        card.records.last.map { Calendar.current.isDate($0.time, inSameDayAs: now) } == true
                    }
                    if !included.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(studied.isEmpty ? String(localized: "自由加練 · 本週學習集", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "自由加練 · 今天練過的 \(studied.count) 張", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale))
                                .font(.subheadline.bold()).foregroundStyle(.secondary)
                            PracticeButtons(targets: studied.isEmpty ? included : studied, pool: included)
                        }
                    }
                    if !drafts.isEmpty { DraftLink(count: drafts.count) }
                    if !results.isEmpty || plan.introduced > 0 {
                        HStack {
                            Label("今天認識 \(plan.introduced) 個新詞", systemImage: "leaf.fill").foregroundStyle(Paper.mint)
                            Spacer()
                            if !results.isEmpty { Text("跨日想起 \(results.filter(\.independent).count) / \(results.count)") }
                        }.font(.subheadline.bold()).paperCard(15)
                    }
                    HStack {
                        Text("最近的學習集").font(.title3.bold())
                        Spacer()
                        Button("查看全部") { library = true }.font(.subheadline.weight(.semibold))
                    }.padding(.top, 4)
                    ForEach(sets.prefix(3)) { SetRow(deck: $0) }
                }
            }.pageWidth().padding(.top, 20).padding(.bottom, 26)
        }.onAppear { now = Date() }
    }

    private func hero(_ plan: DayPlan, _ pending: StudyRound?) -> some View {
        let steps = pending?.queue ?? plan.makeRound().queue
        let fresh = steps.filter { $0.stage == .preview }.count
        let count = Set(steps.map(\.cardID)).count
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 2) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(pending != nil ? String(localized: "接著上次練習", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : (count > 0 ? String(localized: "今日複習", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "目前沒有到期卡", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)))
                        .font(.title2.bold()).foregroundStyle(Paper.ink)
                    if count > 0 {
                        Text(pending != nil ? String(localized: "還有 \(count) 張卡", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "到期 \(count - fresh) 張  ·  新詞 \(fresh) 張", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale))
                            .font(.callout).foregroundStyle(Paper.tint)
                    }
                }
                Spacer(minLength: 0)
                WordArt()
            }
            if count > 0 {
                if plan.due.count > 10 {
                    Text("還有 \(plan.due.count - 10) 張到期卡留到下一輪。").font(.subheadline).foregroundStyle(.secondary)
                }
                Button {
                    do {
                        let current = DayPlan(cards, limit: dailyLimit)
                        let round = try StudyStorage.load(context, cards: cards, plan: current) ?? current.makeRound()
                        guard round.current != nil else { now = Date(); return }
                        try context.persist { try StudyStorage.store(round, in: context) }
                        activeRound = round
                    } catch { issue = error.localizedDescription }
                } label: {
                    Label(pending == nil ? String(localized: "開始本輪", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "繼續第 \(pending!.completed + 1) 步", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale), systemImage: "play.fill")
                }.buttonStyle(FillButton()).accessibilityIdentifier("start")
            } else {
                if !sets.contains(where: \.inToday) {
                    Button("選擇本週學習集") { sheet = .settings }.buttonStyle(FillButton())
                } else {
                    if let date = cards.filter({ $0.scheduled && ($0.introducedAt != nil || $0.lastReviewedAt != nil) && $0.nextReviewAt > now }).map(\.nextReviewAt).min() {
                        Text("下次複習 \(date.formatted(.relative(presentation: .named).locale(locale)))").foregroundStyle(.secondary)
                    } else if plan.availableNew > 0 {
                        Text("今日新詞額度已用完，可到設定調整。").foregroundStyle(.secondary)
                    }
                    if !cards.contains(where: \.scheduled) {
                        Button("到單字庫翻卡") { library = true }.buttonStyle(FillButton(quiet: true))
                    }
                }
            }
        }.paperCard(22)
    }
}

struct StudySettings: View {
    @AppStorage(AppLanguage.key) private var language = AppLanguage.system
    @State private var showingLogin = false
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \StudySet.title) private var sets: [StudySet]
    @AppStorage(FSRSEngine.dailyNewLimitKey) private var limit = 4
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("介面語言", selection: $language) {
                        Text("跟隨系統").tag(AppLanguage.system)
                        Text(verbatim: "繁體中文").tag(AppLanguage.traditionalChinese)
                        Text(verbatim: "English").tag(AppLanguage.english)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("interfaceLanguage")
                } header: {
                    Label("介面語言", systemImage: "globe")
                }
                Section {
                    Stepper("每天最多 \(limit) 個新詞", value: $limit, in: 0...50)
                } footer: { Text("一輪最多 10 張，先練到期卡。設成 0 就只複習舊詞。") }
                Section {
                    ForEach(sets) { IncludeSet(deck: $0, showTitle: true) }
                } header: { Text("本週學習集") } footer: { Text("關閉只會移出今日複習，仍能去單字庫翻卡。") }
                Section("如何看進度") {
                    Text("自由加練不改變排程。選擇題錯題會獨立保存在學習集。\n\n「跨日想起」只計算初學日之後、當天第一次正式回想的結果。提示和猜錯都算需要再練。翻卡、加星號和補答不改變這個結果。")
                }
                AccountSection { showingLogin = true }
            }.navigationTitle("複習設定").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("完成") { dismiss() } }
                .navigationDestination(isPresented: $showingLogin) {
                    ExampleView().navigationBarBackButtonHidden()
                }
        }
    }
}
