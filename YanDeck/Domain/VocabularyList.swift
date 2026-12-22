import Foundation

/// Family sharing intentionally excludes notes, sources, media, tags and progress.
struct VocabularyList {
    private(set) var items: [GeneratedCardDraft] = []
    private(set) var duplicates = 0
    private(set) var invalid = 0
    private(set) var differentMeanings = 0

    static func share(_ cards: [Flashcard]) -> String {
        cards.compactMap { card -> String? in
            guard card.ready, !card.term.clean.isEmpty, !card.definition.clean.isEmpty else { return nil }
            return [card.term, card.definition].map {
                $0.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            }.joined(separator: "\t")
        }.joined(separator: "\n")
    }

    init(text: String, existing: [Flashcard]) {
        var known = [String: Set<String>]()
        for card in existing {
            known[card.term.wordKey, default: []].insert(card.definition.wordKey)
        }
        let input = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").trimmingCharacters(in: CharacterSet(charactersIn: "\u{feff}"))
        let rows = input.contains("\t") ? input.components(separatedBy: "\n").map { $0.components(separatedBy: "\t") }
            : Self.csvRows(input)
        var atStart = true
        for row in rows where row.isEmpty || row.contains(where: { !$0.clean.isEmpty }) {
            defer { atStart = false }
            guard (2...3).contains(row.count) else { invalid += 1; continue }
            let term = row[0].clean
            let definition = row[1].clean
            if atStart && ["term","單字","英文"].contains(term.wordKey)
                && ["definition","定義","中文","解釋"].contains(definition.wordKey) { continue }
            guard !term.isEmpty, !definition.isEmpty, !definition.contains("請補充解釋") else { invalid += 1; continue }
            if known[term.wordKey]?.contains(definition.wordKey) == true { duplicates += 1; continue }
            if known[term.wordKey] != nil { differentMeanings += 1 }
            known[term.wordKey, default: []].insert(definition.wordKey)
            items.append(GeneratedCardDraft(term: term, definition: definition, notes: row.count == 3 ? row[2].clean : ""))
        }
    }

    static func csvRows(_ text: String) -> [[String]] {
        var rows = [[String]](), row = [String](), field = ""
        var quoted = false
        var index = text.startIndex
        while index < text.endIndex {
            let ch = text[index]
            index = text.index(after: index)
            if ch == "\"" && (quoted || field.isEmpty) {
                if quoted && index < text.endIndex && text[index] == "\"" {
                    field.append("\"")
                    index = text.index(after: index)
                } else { quoted.toggle() }
            } else if !quoted && (ch == "," || ch == "\n") {
                row.append(field)
                field = ""
                if ch == "\n" { rows.append(row); row = [] }
            } else { field.append(ch) }
        }
        row.append(field)
        rows.append(quoted ? [] : row)
        return rows
    }
}
