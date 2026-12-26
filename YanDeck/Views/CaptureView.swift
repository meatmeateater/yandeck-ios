import SwiftUI
import SwiftData
import PhotosUI
import Translation
import TipKit
import WrappingHStack

struct CaptureView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var size
    @Query(sort: \StudySet.updatedAt, order: .reverse) private var sets: [StudySet]
    @AppStorage("family.lastSet") private var recent = ""
    let editing: Flashcard?
    private let initial: StudySet?
    @State private var selected: StudySet?
    @State private var newName = ""
    @State private var creating = false
    @State private var mode: Mode
    @State private var term: String
    @State private var meaning: String
    @State private var abbreviation: String
    @State private var source: String
    @State private var note: String
    @State private var details = false
    @State private var expandedText = false
    @State private var showExample = false
    @State private var scanText = ""
    @State private var start: Int?
    @State private var end: Int?
    @State private var scanImage: UIImage?
    @State private var busy = false
    @State private var camera = false
    @State private var photo: PhotosPickerItem?
    @State private var frontItem: PhotosPickerItem?
    @State private var backItem: PhotosPickerItem?
    @State private var front: UIImage?
    @State private var back: UIImage?
    @State private var masks: [OcclusionRect]
    @State private var maskEditor = false
    @State private var batchText = ""
    @State private var dict = false
    @State private var translating = false
    @State private var suggestion = ""
    @State private var issue: String?
    @State private var saved = 0
    @State private var remove = false
    @State private var duplicated = false
    @State private var asDraft = false
    @State private var finishing = false
    @State private var discard = false
    @State private var savedSource = ""
    private var dirty: Bool {
        if finishing { return false }
        return term != (editing?.term ?? "") || meaning != (editing?.definition ?? "") ||
            abbreviation != (editing?.abbreviation ?? "") || note != (editing?.notes ?? "") ||
            source != (editing?.source ?? savedSource) || masks != (editing?.occlusions ?? []) ||
            (editing != nil && (creating || selected?.id != initial?.id)) ||
            front != nil || back != nil || !batchText.isEmpty ||
            (saved == 0 && (!scanText.isEmpty || !newName.clean.isEmpty))
    }

    enum Mode: String, CaseIterable {
        case single = "手動", scan = "拍照／原文", list = "貼詞表"
        var title: LocalizedStringKey {
            switch self {
            case .single: "手動"
            case .scan: "拍照／原文"
            case .list: "貼詞表"
            }
        }
    }

    init(deck: StudySet? = nil, editing: Flashcard? = nil, batch: Bool = false) {
        self.editing = editing
        initial = editing?.studySet ?? deck
        _selected = State(initialValue: editing?.studySet ?? deck)
        _mode = State(initialValue: batch ? .list : .single)
        _term = State(initialValue: editing?.term ?? "")
        _meaning = State(initialValue: editing?.definition ?? "")
        _abbreviation = State(initialValue: editing?.abbreviation ?? "")
        _source = State(initialValue: editing?.source ?? "")
        _note = State(initialValue: editing?.notes ?? "")
        _masks = State(initialValue: editing?.occlusions ?? [])
    }

    private var canSave: Bool { !term.clean.isEmpty || front != nil || editing?.frontImageFile != nil }
    private var canConfirm: Bool {
        canSave && ((!meaning.clean.isEmpty && !meaning.contains("請補充解釋")) ||
            back != nil || editing?.backImageFile != nil || (!masks.isEmpty && masks.allSatisfy { !$0.label.clean.isEmpty }))
    }
    private var matches: [Flashcard] {
        guard !creating, !term.clean.isEmpty else { return [] }
        return (selected?.cards ?? []).filter { $0.id != editing?.id && $0.term.wordKey == term.wordKey }
    }
    private var list: VocabularyList {
        VocabularyList(text: batchText, existing: creating ? [] : selected?.cards ?? [])
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if editing == nil {
                        Picker("收字方式", selection: $mode) {
                            ForEach(Mode.allCases, id: \.self) { Text($0.title).tag($0) }
                        }.pickerStyle(.segmented)
                    }
                    destination
                    if saved > 0 {
                        Label("已收下 \(saved) 張，繼續選下一個詞", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.bold()).foregroundStyle(Paper.mint)
                    }
                    if mode == .list { batchForm }
                    else if size == .regular && mode == .scan {
                        HStack(alignment: .top, spacing: 16) {
                            scanForm.frame(maxWidth: .infinity)
                            wordForm.frame(maxWidth: .infinity)
                        }
                    } else {
                        if mode == .scan { scanForm }
                        wordForm
                    }
                }.pageWidth().padding(.vertical, 12)
            }.scrollDismissesKeyboard(.immediately)
                .scrollBounceBehavior(.basedOnSize)
                .background(Paper.page)
                .safeAreaInset(edge: .bottom) { actions }
                .navigationBarTitleDisplayMode(.inline)
                .navigationTitle(editing == nil ? String(localized: "收字", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "編輯詞卡", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(dirty ? String(localized: "放棄", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : (saved > 0 ? String(localized: "完成", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "取消", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale))) {
                            if dirty { endTyping(); discard = true } else { dismiss() }
                        }.accessibilityIdentifier("closeCapture")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { endTyping() } label: { Image(systemName: "keyboard.chevron.compact.down") }
                            .accessibilityLabel("收起鍵盤")
                    }
                }
        }
        .tint(Paper.tint)
        .onAppear {
            if selected == nil && !creating {
                selected = initial ?? sets.first { $0.id.uuidString == recent } ?? sets.first { $0.catalogID == nil }
                if selected == nil { creating = true }
            }
        }
        .onDisappear { SpeechService.shared.stop(); AudioRecorderService.shared.stopPlayback() }
        .onChange(of: term) { suggestion = "" }
        .onChange(of: scanText) { start = nil; end = nil; expandedText = false }
        .presentationDragIndicator(.visible)
        .presentationContentInteraction(.resizes)
        .interactiveDismissDisabled(dirty || busy)
        .alert("放棄尚未儲存的變更？", isPresented: $discard) {
            Button("繼續編輯", role: .cancel) {}
            Button("放棄變更", role: .destructive) { dismiss() }
        }
        .sheet(isPresented: $showExample) {
            NavigationStack {
                ExampleView(term: term.clean, meaning: meaning.clean) { request, text in
                    guard request.term == term.clean, request.meaning.map({ $0 == meaning.clean }) ?? true else { return }
                    note = ExampleDraft.append(text, to: note)
                    details = true
                }
            }
        }
        .sheet(isPresented: $dict) { SystemDictionarySheet(term: term.clean) }
        .translationPresentation(isPresented: $translating, text: term.clean) { suggestion = $0 }
        .fullScreenCover(isPresented: $camera) {
            CameraPickerView(sourceType: .camera) { image in Task { await scan(image) } }.ignoresSafeArea()
        }
        .sheet(isPresented: $maskEditor) {
            if let image = front ?? MediaStore.shared.loadImage(fileName: editing?.frontImageFile) {
                ImageOcclusionEditorView(image: image, occlusions: $masks)
            }
        }
        .onChange(of: photo) { Task { await load(photo, type: .page); photo = nil } }
        .onChange(of: frontItem) { Task { await load(frontItem, type: .front); frontItem = nil } }
        .onChange(of: backItem) { Task { await load(backItem, type: .back); backItem = nil } }
        .alert("這個詞已在學習集裡", isPresented: $duplicated) {
            Button("另存一張") { save(draft: asDraft) }
            Button("回去核對", role: .cancel) {}
        } message: { Text("確認是不同用法再另存。也可以把新來源與筆記補到原卡。") }
        .alert("刪除這張詞卡和它的進度？", isPresented: $remove) {
            Button("取消", role: .cancel) {}
            Button("刪除", role: .destructive) {
                guard let editing else { return }
                do { try context.persist { context.delete(editing) }; dismiss() }
                catch { issue = error.localizedDescription }
            }
        }
        .issueAlert($issue)
    }

    @ViewBuilder private var destination: some View {
        HStack {
            Image(systemName: "rectangle.stack").foregroundStyle(Paper.tint)
            if creating {
                TextField("我的單字", text: $newName).accessibilityIdentifier("newDeck")
            }
            Menu {
                ForEach(sets) { deck in
                    Button([deck.folder?.name, deck.title].compactMap { $0 }.joined(separator: " · ")) {
                        selected = deck
                        creating = false
                    }
                }
                Button("新增學習集", systemImage: "plus") { creating = true }
            } label: {
                HStack {
                    if !creating { Text(selected?.title ?? String(localized: "我的單字", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)).lineLimit(2); Spacer() }
                    Image(systemName: "chevron.down").font(.caption.bold())
                }.frame(minHeight: 32)
            }.accessibilityLabel("選擇學習集")
        }.paperCard(13)
        if !creating && selected?.inToday == false {
            Text("這個學習集未列入今日。可在複習設定開啟。").font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var wordForm: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("要背的詞").font(.subheadline.bold()).foregroundStyle(Paper.tint)
                TextField("例如 range of motion", text: $term, axis: .vertical)
                    .font(.title3.weight(.medium)).textInputAutocapitalization(.never)
                    .autocorrectionDisabled().accessibilityIdentifier("term")
                HStack(spacing: 12) {
                    Button("字典") { dict = true }.disabled(term.clean.isEmpty)
                    Button("翻譯") { translating = true }.disabled(term.clean.isEmpty)
                    Spacer()
                    SpeakButtons(text: term, language: selected?.frontLang ?? "en-US")
                }.font(.subheadline.bold())
                Divider()
                Text("這裡的意思").font(.subheadline.bold()).foregroundStyle(Paper.tint).padding(.top, 8)
                TextField("例如 關節活動度", text: $meaning, axis: .vertical)
                    .lineLimit(2...8).accessibilityIdentifier("meaning")
                if !suggestion.isEmpty {
                    Text("翻譯建議 · \(suggestion)").font(.subheadline)
                    Button(meaning.clean.isEmpty ? String(localized: "採用建議", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "用建議取代目前解釋", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)) {
                        meaning = suggestion
                        suggestion = ""
                    }.font(.subheadline.bold())
                }
                if !term.clean.isEmpty {
                    Button {
                        endTyping()
                        showExample = true
                    } label: {
                        Label("AI 例句", systemImage: "sparkles").font(.subheadline.bold())
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .background(Paper.wash, in: Capsule())
                    }.accessibilityIdentifier("example")
                }
            }.paperCard()
            ForEach(matches) { original in
                VStack(alignment: .leading, spacing: 8) {
                    Label("已有同名詞卡", systemImage: "rectangle.on.rectangle").font(.headline)
                    Text(original.definition.isEmpty ? String(localized: "待確認", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : original.definition)
                    if !original.source.isEmpty { Text(original.source).foregroundStyle(.secondary) }
                    if editing == nil && (!source.clean.isEmpty || !note.clean.isEmpty) {
                        Button("只補來源和筆記到此卡") { append(to: original) }
                    }
                }.paperCard()
            }
            extras
            if editing != nil {
                Text("修正錯字會保留進度。若要背不同詞義，請另外收一張卡。")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("刪除詞卡", role: .destructive) { remove = true }.padding(.vertical, 12)
            }
        }
    }

    private var extras: some View {
        DisclosureGroup("縮寫、原句、來源與圖片", isExpanded: $details) {
            VStack(alignment: .leading, spacing: 14) {
                TextField("縮寫，例如 ROM", text: $abbreviation).autocorrectionDisabled()
                Divider()
                TextField("原句或私人筆記", text: $note, axis: .vertical).lineLimit(2...8)
                Divider()
                TextField("講義名稱、頁碼", text: $source, axis: .vertical)
                Divider()
                HStack {
                    PhotosPicker(selection: $frontItem, matching: .images) { Label("正面圖", systemImage: "photo") }
                    Spacer()
                    PhotosPicker(selection: $backItem, matching: .images) { Label("背面圖", systemImage: "photo") }
                }
                Text("正面圖會隨題目顯示，背面圖在翻面或作答後顯示。").font(.footnote).foregroundStyle(.secondary)
                if let scanImage { Button("把掃描的照片當正面圖") { front = scanImage; masks = [] } }
                HStack {
                    if let image = front ?? MediaStore.shared.loadThumbnail(fileName: editing?.frontImageFile) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 95).accessibilityLabel("正面")
                    }
                    if let image = back ?? MediaStore.shared.loadThumbnail(fileName: editing?.backImageFile) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 95).accessibilityLabel("背面")
                    }
                }
                if front != nil || editing?.frontImageFile != nil {
                    Button("編輯正面遮罩（\(masks.count) 格）") { maskEditor = true }
                    Text("一張圖先考一個位置。多格圖只供自由翻卡。").font(.footnote).foregroundStyle(.secondary)
                }
                if let file = editing?.customAudioFile {
                    Button("播放原錄音") { AudioRecorderService.shared.play(fileName: file) }
                }
            }.padding(.top, 10)
        }.paperCard()
    }

    private var actions: some View {
        Group {
            if mode == .list {
                Button("確認加入 \(list.items.count) 張") { saveList() }
                    .buttonStyle(FillButton()).disabled(list.items.isEmpty).accessibilityIdentifier("saveList")
            } else {
                HStack {
                    Button("先存待確認") { requestSave(true) }.buttonStyle(FillButton(quiet: true))
                        .disabled(!canSave).accessibilityIdentifier("draft")
                    Button(editing == nil ? String(localized: "確認加入", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "確認儲存", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)) { requestSave(false) }
                        .buttonStyle(FillButton()).disabled(!canConfirm).accessibilityIdentifier("confirm")
                }
            }
        }.disabled(busy || finishing).pageWidth().padding(.vertical, 8).background(.regularMaterial)
    }

    private var batchForm: some View {
        let preview = list
        return VStack(alignment: .leading, spacing: 12) {
            Text("每行一張，英文和中文用 Tab 或逗號分隔。可直接貼上試算表的兩欄。")
                .font(.subheadline).foregroundStyle(.secondary)
            TextField("flexion,屈曲\nextension,伸直", text: $batchText, axis: .vertical)
                .lineLimit(5...12).textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityIdentifier("listInput").paperCard()
            Text("預覽 · \(preview.items.count) 張").font(.headline)
            Text("略過 \(preview.duplicates) 筆重複、\(preview.invalid) 筆格式不完整。另存 \(preview.differentMeanings) 筆同詞不同義。")
                .font(.footnote).foregroundStyle(.secondary)
            LazyVStack(alignment: .leading) {
                ForEach(preview.items) { draft in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(draft.term).bold()
                        Text(draft.definition)
                        if !draft.notes.isEmpty { Text(draft.notes).font(.footnote).foregroundStyle(.secondary) }
                    }.paperCard(13)
                }
            }
        }
    }


    private var scanForm: some View {
        let tokens = SourceWord.tokens(in: scanText)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { camera = true } label: { Label("拍講義", systemImage: "camera") }
                    .disabled(!CameraPickerView.isCameraAvailable)
                Spacer()
                PhotosPicker(selection: $photo, matching: .images) { Label("選照片", systemImage: "photo") }
            }.disabled(busy).font(.headline)
            if busy { ProgressView("正在裝置上辨識…") }
            if let scanImage {
                Image(uiImage: scanImage).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: 175)
            }
            TextField("也可以貼上原文，或在這裡修正辨識結果", text: $scanText, axis: .vertical)
                .lineLimit(2...6).textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityIdentifier("sourceText")
            if !tokens.isEmpty {
                if tokens.count > 1 {
                    TipView(PhraseTip())
                }
                WrappingHStack(alignment: .leading, horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(tokens.prefix(expandedText ? tokens.count : 20)) { token in
                        let picked = start.map {
                            min($0, end ?? $0) <= token.id && token.id <= max($0, end ?? $0)
                        } ?? false
                        Button(token.value) {
                            endTyping()
                            if let first = start, end == nil, tokens.indices.contains(first) {
                                if first != token.id { PhraseTip().invalidate(reason: .actionPerformed) }
                                end = token.id
                                term = SourceWord.phrase(scanText, from: tokens[first], through: token)
                            } else { start = token.id; end = nil; term = token.value }
                        }.buttonStyle(.borderedProminent).tint(picked ? Color(hex: "A53B60") : Color(hex: "685779"))
                            .accessibilityIdentifier("token.\(token.id)")
                    }
                }
                if tokens.count > 20 {
                    Button(expandedText ? String(localized: "收合原文", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "展開全文", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)) { expandedText.toggle() }
                        .accessibilityIdentifier("expandWords")
                }
                Button("把原文加到筆記") {
                    note = [note.clean, scanText.clean].filter { !$0.isEmpty }.joined(separator: "\n")
                    details = true
                }.font(.footnote.bold())
            }
        }.paperCard()
    }

    private func endTyping() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    enum Attachment { case page, front, back }
    @MainActor private func load(_ item: PhotosPickerItem?, type: Attachment) async {
        guard let item else { return }
        busy = true
        defer { busy = false }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else { throw OCRServiceError.invalidImage }
            switch type {
            case .page: await scan(image)
            case .front: front = image; masks = []; details = true
            case .back: back = image; details = true
            }
        } catch { issue = error.localizedDescription }
    }

    @MainActor private func scan(_ image: UIImage) async {
        busy = true
        defer { busy = false }
        scanImage = image
        do {
            let lines = try await OCRService.recognizeLines(from: image)
            if lines.isEmpty { issue = String(localized: "沒有找到文字。可對照照片手動輸入，或重拍清楚一點。", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) }
            else { scanText = lines.joined(separator: "\n") }
        } catch { issue = error.localizedDescription }
    }

    private func requestSave(_ draft: Bool) {
        guard !finishing else { return }
        if !matches.isEmpty && (editing == nil || editing?.term.wordKey != term.wordKey || editing?.studySet?.id != selected?.id) {
            asDraft = draft
            duplicated = true
        } else { save(draft: draft) }
    }

    private func target() -> StudySet {
        if !creating, let selected { return selected }
        let deck = StudySet(title: newName.clean.isEmpty ? String(localized: "我的單字", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : newName.clean)
        context.insert(deck)
        return deck
    }

    private func save(draft: Bool) {
        guard !finishing, canSave, draft || canConfirm else { return }
        var files = [String]()
        do {
            let deck = target()
            try context.persist {
                let card = editing ?? Flashcard(term: term.clean, definition: meaning.clean)
                if editing == nil { context.insert(card) }
                if card.studySet?.id != deck.id {
                    card.sortOrder = (deck.cards.map(\.sortOrder).max() ?? -1) + 1
                    card.studySet = deck
                }
                card.term = term.clean
                card.definition = meaning.clean
                card.isDraft = draft
                card.notes = note.clean
                card.source = source.clean
                card.abbreviation = abbreviation.clean
                if let front {
                    let file = try MediaStore.shared.saveImage(front)
                    files.append(file)
                    card.frontImageFile = file
                }
                if let back {
                    let file = try MediaStore.shared.saveImage(back)
                    files.append(file)
                    card.backImageFile = file
                }
                card.occlusions = masks
                deck.updatedAt = Date()
            }
            finish(deck)
        } catch {
            for file in files { MediaStore.shared.deleteMedia(fileName: file) }
            issue = error.localizedDescription
        }
    }

    private func append(to card: Flashcard) {
        guard let deck = card.studySet else { return }
        do {
            try context.persist {
                if !source.clean.isEmpty && card.source != source.clean {
                    card.source = [card.source, source.clean].filter { !$0.isEmpty }.joined(separator: "\n")
                }
                if !note.clean.isEmpty && card.notes != note.clean {
                    card.notes = [card.notes, note.clean].filter { !$0.isEmpty }.joined(separator: "\n")
                }
                deck.updatedAt = Date()
            }
            finish(deck)
        } catch { issue = error.localizedDescription }
    }

    private func saveList() {
        let items = list.items
        guard !items.isEmpty, !finishing else { return }
        do {
            let deck = target()
            try context.persist {
                let offset = (deck.cards.map(\.sortOrder).max() ?? -1) + 1
                for (index, item) in items.enumerated() {
                    context.insert(Flashcard(term: item.term, definition: item.definition, notes: item.notes,
                                             sortOrder: offset + index, studySet: deck))
                }
                deck.updatedAt = Date()
            }
            finish(deck)
        } catch { issue = error.localizedDescription }
    }

    private func finish(_ deck: StudySet) {
        recent = deck.id.uuidString
        guard mode == .scan && editing == nil else { finishing = true; dismiss(); return }
        endTyping()
        saved += 1
        savedSource = source
        selected = deck
        creating = false
        term = ""
        meaning = ""
        abbreviation = ""
        note = ""
        start = nil
        end = nil
        front = nil
        back = nil
        masks = []
    }
}
