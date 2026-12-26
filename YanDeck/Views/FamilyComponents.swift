import SwiftUI
import SwiftData

enum Paper {
    static let page = YanTheme.adaptive(light: "F7F6FA", dark: "16141C")
    static let sheet = YanTheme.adaptive(light: "FFFFFF", dark: "24212F")
    static let tint = YanTheme.adaptive(light: "993958", dark: "FFABC6")
    static let wash = YanTheme.adaptive(light: "F9E8EE", dark: "452739")
    static let ink = YanTheme.adaptive(light: "30243D", dark: "FEF6FF")
    static let mint = YanTheme.adaptive(light: "1D756B", dark: "83E1CC")
    static let violet = YanTheme.adaptive(light: "6747A3", dark: "C3B1FF")
}

struct FillButton: ButtonStyle {
    var quiet = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline)
            .foregroundStyle(quiet ? Paper.tint : Color.white)
            .padding(.horizontal, 10).padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(quiet ? Paper.wash : Color(hex: "A53B60"), in: .rect(cornerRadius: 17))
            .opacity(enabled ? (configuration.isPressed ? 0.68 : 1) : 0.42)
            .contentShape(Rectangle())
    }
}

extension View {
    func paperCard(_ inset: CGFloat = 18) -> some View {
        padding(inset).frame(maxWidth: .infinity, alignment: .leading)
            .background(Paper.sheet, in: .rect(cornerRadius: 22))
            .shadow(color: Color.black.opacity(0.045), radius: 9, x: 0, y: 4)
    }

    func issueAlert(_ issue: Binding<String?>) -> some View {
        alert("請再試一次", isPresented: Binding(get: { issue.wrappedValue != nil },
                                                 set: { if !$0 { issue.wrappedValue = nil } })) {
            Button("好", role: .cancel) { issue.wrappedValue = nil }
        } message: { Text(issue.wrappedValue ?? "") }
    }

    func pageWidth() -> some View {
        padding(.horizontal, 18).frame(maxWidth: 744).frame(maxWidth: .infinity)
    }
}

// A miniature stack of vocabulary cards, also used on the round summary.
struct WordArt: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 13).fill(Color(hex: "784A89"))
                .rotationEffect(.degrees(-16)).offset(x: -12, y: 2)
            RoundedRectangle(cornerRadius: 13).fill(Color(hex: "EC89A4"))
                .rotationEffect(.degrees(-3)).offset(y: -5)
            ZStack {
                RoundedRectangle(cornerRadius: 13).fill(.white)
                Text("Aa").font(.system(size: 34, weight: .bold, design: .serif)).foregroundStyle(Color(hex: "633454"))
                Image(systemName: "star.fill").font(.caption2).foregroundStyle(.orange).offset(x: 32, y: -21)
            }
            .shadow(color: .black.opacity(0.09), radius: 5, y: 4)
            .rotationEffect(.degrees(10)).offset(x: 11, y: 6)
            Image(systemName: "sparkle").font(.title3).foregroundStyle(Color(hex: "EBAC41")).offset(x: -58, y: -39)
        }
        .frame(width: 94, height: 68).frame(width: 138, height: 112).accessibilityHidden(true)
    }
}

struct SetRow: View {
    var deck: StudySet
    var body: some View {
        NavigationLink {
            DeckView(deck: deck)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "rectangle.stack.fill")
                    .font(.title2).foregroundStyle(deck.inToday ? Paper.tint : Paper.violet)
                    .frame(width: 48, height: 52)
                    .background((deck.inToday ? Paper.wash : Paper.violet.opacity(0.1)), in: .rect(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 5) {
                    Text(deck.title).font(.headline).foregroundStyle(Paper.ink).lineLimit(2)
                    Text([deck.folder?.name, String(localized: "\(deck.cards.count) 張", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale), deck.inToday ? String(localized: "列入今日", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            }.paperCard(15)
        }.buttonStyle(.plain).accessibilityIdentifier("deck.\(deck.title)")
    }
}

struct StarButton: View {
    @Environment(\.modelContext) private var context
    @State private var issue: String?
    let card: Flashcard
    var body: some View {
        Button {
            do { try context.persist { card.isStarred.toggle() } }
            catch { issue = error.localizedDescription }
        } label: {
            Image(systemName: card.isStarred ? "star.fill" : "star")
                .foregroundStyle(card.isStarred ? Color.orange : Color.secondary)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(card.isStarred ? String(localized: "取消星號", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "加星號", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale))
            .accessibilityIdentifier("star.\(card.displayTerm)").issueAlert($issue)
    }
}

struct WordRow: View {
    let card: Flashcard
    @State private var editing = false
    var body: some View {
        HStack(spacing: 6) {
            Button { editing = true } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(card.displayTerm).font(.headline).foregroundStyle(Paper.ink)
                    if !card.definition.isEmpty {
                        Text(card.definition).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    }
                    if card.choiceAttempts > 0 {
                        let status = card.choicePending ? String(localized: "待重考", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "上次答對", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)
                        Text("\(status) · 選擇題答對 \(card.choiceAttempts - card.choiceMisses) / \(card.choiceAttempts)")
                            .font(.caption.bold()).foregroundStyle(card.choicePending ? Paper.tint : Paper.mint)
                    }
                    if !card.ready { Text("待確認").font(.caption.bold()).foregroundStyle(Paper.tint) }
                    else if card.occlusions.count > 1 { Text("多格圖 · 不列入今日").font(.caption).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("edit.\(card.displayTerm)")
            StarButton(card: card)
        }.paperCard(15).sheet(isPresented: $editing) { CaptureView(editing: card) }
    }
}

struct SpeakButtons: View {
    var text: String
    var language: String = "en-US"
    var body: some View {
        ForEach([false, true], id: \.self) { slow in
            Button {
                AudioRecorderService.shared.stopPlayback()
                SpeechService.shared.speak(text, languageCode: language, slow: slow)
            } label: {
                Image(systemName: slow ? "tortoise" : "speaker.wave.2")
                    .frame(width: 42, height: 44).contentShape(Rectangle())
            }.buttonStyle(.borderless).accessibilityLabel(slow ? String(localized: "慢速朗讀", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) : String(localized: "朗讀", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale))
                .disabled(text.clean.isEmpty)
        }
    }
}

struct IncludeSet: View {
    @Environment(\.modelContext) private var context
    @State private var issue: String?
    let deck: StudySet
    var showTitle = false
    var body: some View {
        Toggle(showTitle ? deck.title : String(localized: "列入今日複習", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale), isOn: Binding(get: { deck.inToday }, set: { include in
            do { try context.persist { deck.inToday = include } }
            catch { issue = error.localizedDescription }
        })).tint(Paper.mint).issueAlert($issue)
    }
}
