import SwiftUI
import TipKit
import SwiftData
import UniformTypeIdentifiers

struct LibraryView: View {
    let sets: [StudySet]
    let cards: [Flashcard]
    @Binding var restore: Bool
    var paste: () -> Void
    @State private var search = ""
    @State private var newSet = false
    @State private var course = ""
    @State private var starred = false
    @State private var expanded = false
    @State private var issue: String?
    @Environment(\.modelContext) private var context

    var body: some View {
        let matches = sets.filter { deck in
            (course.isEmpty || deck.folder?.name == course) &&
            (search.clean.isEmpty || deck.title.localizedCaseInsensitiveContains(search.clean) ||
             deck.folder?.name.localizedCaseInsensitiveContains(search.clean) == true)
        }
        let words = cards.filter {
            ($0.studySet?.folder?.name == course || course.isEmpty) && (!starred || $0.isStarred) && $0.containsText(search)
        }
        let courses = Set(sets.compactMap { $0.folder?.name }).sorted()
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("單字庫").font(.largeTitle.bold()).foregroundStyle(Paper.ink)
                    Spacer()
                    Menu {
                        Button("新增學習集", systemImage: "rectangle.stack.badge.plus") { newSet = true }
                        Button("貼上詞表", systemImage: "doc.on.clipboard", action: paste)
                        Button("還原個人備份", systemImage: "arrow.down.doc") { restore = true }
                    } label: {
                        Image(systemName: "plus").font(.title3.bold()).frame(width: 46, height: 46)
                            .background(Paper.sheet, in: Circle())
                    }.accessibilityLabel("新增或匯入")
                }
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜尋學習集、單字、縮寫或中文", text: $search)
                        .autocorrectionDisabled().textInputAutocapitalization(.never).accessibilityIdentifier("search")
                    if !search.isEmpty { Button("清除") { search = "" }.font(.caption) }
                }.paperCard(15)
                HStack {
                    Menu {
                        Button("全部課程") { course = "" }
                        ForEach(courses, id: \.self) { name in Button(name) { course = name } }
                    } label: {
                        Label(course.isEmpty ? String(localized: "全部課程", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : course, systemImage: "chevron.down")
                    }
                    Spacer()
                    Button { starred.toggle() } label: {
                        Label(String(localized: "星號", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale), systemImage: starred ? "star.fill" : "star")
                    }.foregroundStyle(starred ? Color.orange : Paper.tint).accessibilityIdentifier("onlyStar")
                }.font(.headline).frame(minHeight: 42)
                if !starred {
                    if course.isEmpty && search.clean.isEmpty {
                        let originals = matches.filter { $0.catalogID != nil }.sorted { $0.title < $1.title }
                        DisclosureGroup(isExpanded: $expanded) {
                            ForEach(originals) { SetRow(deck: $0).padding(.top, 8) }
                            if originals.count < OriginalLibrary.packs.count {
                                Button("補回未匯入的原版教材") { install(restore: true) }.padding(.top, 10)
                            }
                        } label: {
                            Label("原版教材 · \(originals.count) 組", systemImage: "books.vertical.fill")
                                .font(.headline).frame(minHeight: 42)
                        }.padding(.horizontal, 6)
                        ForEach(matches.filter { $0.catalogID == nil }) { SetRow(deck: $0) }
                    } else {
                        ForEach(matches) { SetRow(deck: $0) }
                    }
                }
                if !search.clean.isEmpty || starred {
                    Text("符合的詞卡 · \(words.count)").font(.headline)
                    ForEach(words) { WordRow(card: $0) }
                } else {
                    if sets.isEmpty {
                        Button("新增學習集") { newSet = true }.buttonStyle(FillButton())
                        Button("貼上詞表", action: paste).buttonStyle(FillButton(quiet: true))
                    }
                    let drafts = cards.filter { !$0.ready }.count
                    if drafts > 0 { DraftLink(count: drafts) }
                    if !sets.contains(where: { $0.title == PracticeSample.name }) {
                        Button {
                            do { try PracticeSample.insert(into: context) } catch { issue = error.localizedDescription }
                        } label: {
                            Label("加入物理治療示例 · 12 張", systemImage: "text.book.closed")
                                .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 46)
                        }.accessibilityIdentifier("sample")
                    }
                }
            }.pageWidth().padding(.vertical, 20)
        }.scrollDismissesKeyboard(.interactively)
            .task { install() }
            .sheet(isPresented: $newSet) { SetEditor() }
            .issueAlert($issue)
    }
    private func install(restore: Bool = false) {
        do { try OriginalLibrary.install(context, restore: restore) }
        catch { issue = String(localized: "原版教材未完整匯入，請重試。\(error.localizedDescription)", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) }
    }
}

enum PracticeSample {
    static let name = "物理治療 · 關節動作"
    static let entries = [
        ("range of motion", "關節活動度", "ROM"), ("shoulder abduction", "肩關節外展", ""),
        ("shoulder adduction", "肩關節內收", ""), ("elbow flexion", "肘關節屈曲", ""),
        ("elbow extension", "肘關節伸直", ""), ("ankle dorsiflexion", "踝關節背屈", ""),
        ("plantar flexion", "蹠屈", ""), ("forearm pronation", "前臂旋前", ""),
        ("forearm supination", "前臂旋後", ""), ("internal rotation", "內旋", ""),
        ("external rotation", "外旋", ""), ("active range of motion", "主動關節活動度", "AROM")
    ]
    static func insert(into context: ModelContext) throws {
        try context.persist {
            let deck = StudySet(title: name, folder: Folder(name: "肌動學"))
            context.insert(deck)
            for (index, item) in entries.enumerated() {
                let card = Flashcard(term: item.0, definition: item.1, sortOrder: index, studySet: deck)
                card.abbreviation = item.2
                context.insert(card)
            }
        }
    }
}

struct DraftLink: View {
    let count: Int
    var body: some View {
        NavigationLink {
            DraftList()
        } label: {
            HStack {
                Label("\(count) 張待確認", systemImage: "square.and.pencil").font(.headline)
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold())
            }.paperCard(16)
        }.accessibilityIdentifier("draftList")
    }
}

struct DraftList: View {
    @Query(sort: \Flashcard.createdAt, order: .reverse) private var cards: [Flashcard]
    var body: some View {
        let drafts = cards.filter { !$0.ready }
        ScrollView {
            LazyVStack(spacing: 12) {
                if drafts.isEmpty { ContentUnavailableView("都確認好了", systemImage: "checkmark.circle") }
                ForEach(drafts) { WordRow(card: $0) }
            }.pageWidth().padding(.vertical)
        }.background(Paper.page).navigationTitle("待確認")
    }
}

struct SetEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Folder.name) private var folders: [Folder]
    let deck: StudySet?
    @State private var name: String
    @State private var course: String
    @State private var include: Bool
    @State private var issue: String?
    @AppStorage("family.lastSet") private var recent = ""
    init(deck: StudySet? = nil) {
        self.deck = deck
        _name = State(initialValue: deck?.title ?? "")
        _course = State(initialValue: deck?.folder?.name ?? "")
        _include = State(initialValue: deck?.inToday ?? true)
    }
    var body: some View {
        NavigationStack {
            Form {
                TextField("學習集名稱", text: $name)
                HStack {
                    TextField("課程（選填）", text: $course)
                    if !folders.isEmpty {
                        Menu("選擇") {
                            ForEach(folders) { folder in Button(folder.name) { course = folder.name } }
                        }
                    }
                }
                Toggle("列入今日複習", isOn: $include)
            }.navigationTitle(deck == nil ? String(localized: "新增學習集", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "編輯學習集", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("儲存") {
                            let current = deck ?? StudySet(title: name.clean)
                            do {
                                try context.persist {
                                    if deck == nil { context.insert(current) }
                                    current.title = name.clean
                                    current.folder = course.clean.isEmpty ? nil :
                                        folders.first { $0.name == course.clean } ?? Folder(name: course.clean)
                                    current.inToday = include
                                    current.updatedAt = Date()
                                }
                                recent = current.id.uuidString
                                dismiss()
                            } catch { issue = error.localizedDescription }
                        }.disabled(name.clean.isEmpty)
                    }
                }.issueAlert($issue)
        }
    }
}

struct DeckView: View {
    let deck: StudySet
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var filter: Scope = .all
    @State private var add = false
    @State private var edit = false
    @State private var browse = false
    @State private var wrongQuiz: ChoiceRun?
    @State private var remove = false
    @State private var exporting = false
    @State private var backup: YanDeckBinaryDocument?
    @State private var issue: String?
    enum Scope: String, CaseIterable {
        case all = "全部", star = "星號", missed = "再練", incorrect = "錯題", pending = "待確認"
        var title: LocalizedStringKey {
            switch self {
            case .all: "全部"
            case .star: "星號"
            case .missed: "再練"
            case .incorrect: "錯題"
            case .pending: "待確認"
            }
        }
        func matches(_ card: Flashcard) -> Bool {
            switch self {
            case .all: true
            case .star: card.isStarred
            case .missed: card.needsWork
            case .incorrect: card.choicePending && card.canQuiz
            case .pending: !card.ready
            }
        }
    }
    private var visible: [Flashcard] { deck.sortedCards.filter(filter.matches) }
    private var shareText: String { VocabularyList.share(deck.sortedCards) }

    var body: some View {
        let cards = visible
        let ready = cards.filter(\.ready)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 14) {
                    if let name = deck.folder?.name {
                        Label(name, systemImage: "folder").font(.subheadline).foregroundStyle(Paper.tint)
                    }
                    Text(deck.title).font(.title.bold()).foregroundStyle(Paper.ink)
                    IncludeSet(deck: deck)
                    Divider()
                    Button { browse = true } label: {
                        Label("單字卡  ·  \(ready.count) 張", systemImage: "rectangle.on.rectangle.angled")
                    }.buttonStyle(FillButton()).disabled(ready.isEmpty).accessibilityIdentifier("browse")
                    PracticeButtons(targets: ready, pool: deck.sortedCards, reviewTitle: "複習")
                    let tested = deck.cards.filter { $0.canQuiz && $0.choiceAttempts > 0 }
                    let pending = tested.filter(\.choicePending).count
                    if !tested.isEmpty {
                        let total = deck.cards.filter(\.canQuiz).count
                        ProgressView(value: Double(tested.count - pending), total: Double(total)) {
                            Text("選擇題 · 上次答對 \(tested.count - pending) / \(total) 張")
                                .font(.subheadline.bold()).foregroundStyle(Paper.mint)
                        }.tint(Paper.mint)
                    }
                    if pending > 0 {
                        TipView(MissedCardsTip())
                        Button("只考錯題 · \(pending) 張") {
                            MissedCardsTip().invalidate(reason: .actionPerformed)
                            wrongQuiz = ChoiceRun(targets: deck.sortedCards.filter(\.choicePending), pool: deck.sortedCards)
                        }
                            .font(.subheadline.bold()).accessibilityIdentifier("onlyWrong")
                    }
                    Text("「再練」是今日自評，「錯題」是選擇題答錯的詞。加練不改變排程。")
                        .font(.footnote).foregroundStyle(.secondary)
                }.paperCard()
                HStack {
                    Text("詞卡 · \(cards.count)").font(.title3.bold())
                    Spacer()
                    Button("收字", systemImage: "plus") { add = true }.font(.headline)
                }.padding(.top, 4)
                Picker("範圍", selection: $filter) {
                    ForEach(Scope.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented)
                if cards.isEmpty {
                    ContentUnavailableView(filter == .incorrect ? String(localized: "目前沒有選擇題錯題", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "這裡還沒有詞卡", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale), systemImage: "rectangle.stack")
                }
                ForEach(cards) { WordRow(card: $0) }
            }.pageWidth().padding(.vertical)
        }.background(Paper.page).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("編輯學習集", systemImage: "pencil") { edit = true }
                        if !shareText.isEmpty {
                            Section("分享教材 · 僅已確認的詞與意思") {
                                ShareLink(item: shareText) { Label("分享兩欄詞表", systemImage: "square.and.arrow.up") }
                                Button("複製兩欄詞表", systemImage: "doc.on.doc") {
                                    UIPasteboard.general.string = shareText
                                }
                            }
                        }
                        Section("個人備份 · 含進度、筆記和媒體") {
                            Button("儲存 .yandeck", systemImage: "arrow.down.doc") {
                                do {
                                    backup = try YanDeckBinaryDocument(data: DeckPackageCodec.exportPackage(studySet: deck))
                                    exporting = true
                                } catch { issue = error.localizedDescription }
                            }
                        }
                        Button("刪除學習集", systemImage: "trash", role: .destructive) { remove = true }
                    } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("管理學習集")
                }
            }
            .sheet(isPresented: $edit) { SetEditor(deck: deck) }
            .sheet(isPresented: $add) { CaptureView(deck: deck) }
            .fullScreenCover(item: $wrongQuiz) { ChoiceView(run: $0) }
            .fullScreenCover(isPresented: $browse) { BrowserView(cards: ready) }
            .fileExporter(isPresented: $exporting, document: backup, contentType: .yanDeckPackage,
                          defaultFilename: deck.title.replacingOccurrences(of: "/", with: "-")) { result in
                if case .failure(let error) = result { issue = error.localizedDescription }
                backup = nil
            }
            .alert("要刪除這個學習集和全部 \(deck.cards.count) 張卡嗎？", isPresented: $remove) {
                Button("取消", role: .cancel) {}
                Button("刪除", role: .destructive) {
                    do { try context.persist { context.delete(deck) }; dismiss() }
                    catch { issue = error.localizedDescription }
                }
            }.issueAlert($issue)
    }
}

struct RestorePackage: ViewModifier {
    @Environment(\.modelContext) private var context
    @Binding var show: Bool
    @State private var data: Data?
    @State private var description = ""
    @State private var confirm = false
    @State private var issue: String?
    @State private var done = false

    func body(content: Content) -> some View {
        content.fileImporter(isPresented: $show, allowedContentTypes: [.yanDeckPackage, .data]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let input = try Data(contentsOf: url)
                let archive = try DeckPackageCodec.unpack(input)
                description = String(localized: "「\(archive.title)」共 \(archive.cards.count) 張，含原使用者的進度與私人資料。會新增一份副本，預設不列入今日。", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)
                data = input
                confirm = true
            } catch { issue = error.localizedDescription }
        }
        .alert("還原個人備份？", isPresented: $confirm) {
            Button("取消", role: .cancel) { data = nil }
            Button("另存副本") {
                guard let data else { return }
                do { try DeckPackageCodec.importPackage(data, into: context); done = true }
                catch { issue = error.localizedDescription }
                self.data = nil
            }
        } message: { Text(description) }
        .alert("已還原至單字庫", isPresented: $done) { Button("好") {} }
        .issueAlert($issue)
    }
}
