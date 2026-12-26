import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let yanDeckPackage = UTType(importedAs: "com.yandeck.package", conformingTo: .data)
}

enum TransferError: LocalizedError {
    case media
    var errorDescription: String? { String(localized: "備份中的照片或錄音不完整，請在來源裝置確認後重新匯出。", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale) }
}

enum DeckPackageError: LocalizedError {
    case invalidArchive

    var errorDescription: String? {
        switch self {
        case .invalidArchive:
            return String(localized: "無法解析 YanDeck 牌組檔，請確認檔案格式是否正確。", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)
        }
    }
}

struct YanDeckCardPayload: Codable {
    let term: String
    let definition: String
    let notes: String
    let sortOrder: Int
    let isStarred: Bool
    let frontImageFile: String?
    let backImageFile: String?
    let customAudioFile: String?
    let occlusions: [OcclusionRect]
    let masteryRaw: Int
    let srsRepetition: Int
    let srsIntervalDays: Double
    let srsEaseFactor: Double
    let nextReviewAt: Date
    let fsrsStability: Double?
    let fsrsDifficulty: Double?
    let lastReviewedAt: Date?
    let phoneticOrMorphology: String?
    var isDraft: Bool?
    var abbreviation: String?
    var source: String?
    var introducedAt: Date?
    var history: Data?
    var choiceAttempts: Int?
    var choiceMisses: Int?
    var choicePending: Bool?
}

struct YanDeckArchivePayload: Codable {
    let formatVersion: Int
    let exportedAt: Date
    let title: String
    let summary: String
    let frontLang: String
    let backLang: String
    let tagNames: [String]
    let cards: [YanDeckCardPayload]
    let mediaBlobs: [String: Data]
    var course: String?
}

enum DeckPackageCodec {
    static func parseDelimitedText(
        _ text: String,
        fieldDelimiter: String = "\t",
        rowDelimiter: String = "\n"
    ) -> [GeneratedCardDraft] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let actualRowSep = rowDelimiter.isEmpty ? "\n" : rowDelimiter
        let rows = normalized.components(separatedBy: actualRowSep)
        let actualFieldSep = fieldDelimiter.isEmpty ? "\t" : fieldDelimiter

        var drafts: [GeneratedCardDraft] = []
        for rawRow in rows {
            let trimmedRow = rawRow.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedRow.isEmpty else { continue }

            let columns = splitFields(trimmedRow, separator: actualFieldSep)
            guard columns.count >= 2 else { continue }
            let term = columns[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let definition = columns[1].trimmingCharacters(in: .whitespacesAndNewlines)
            let notes = columns.count >= 3 ? columns[2].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            if !term.isEmpty || !definition.isEmpty {
                drafts.append(GeneratedCardDraft(term: term, definition: definition, notes: notes))
            }
        }
        return drafts
    }

    private static func splitFields(_ row: String, separator: String) -> [String] {
        if separator == "," && row.contains("\"") {
            var fields: [String] = []
            var current = ""
            var inQuotes = false
            var idx = row.startIndex
            while idx < row.endIndex {
                let ch = row[idx]
                if ch == "\"" {
                    let next = row.index(after: idx)
                    if inQuotes && next < row.endIndex && row[next] == "\"" {
                        current.append("\"")
                        idx = next
                    } else {
                        inQuotes.toggle()
                    }
                } else if ch == "," && !inQuotes {
                    fields.append(current)
                    current = ""
                } else {
                    current.append(ch)
                }
                idx = row.index(after: idx)
            }
            fields.append(current)
            return fields
        }
        return row.components(separatedBy: separator)
    }

    static func exportCSV(studySet: StudySet) -> String {
        var lines = ["Term,Definition,Notes"]
        for card in studySet.sortedCards {
            lines.append([
                escapeCSVField(card.term),
                escapeCSVField(card.definition),
                escapeCSVField(card.notes)
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    private static func escapeCSVField(_ field: String) -> String {
        let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
        if escaped.contains(",") || escaped.contains("\"") || escaped.contains("\n") {
            return "\"\(escaped)\""
        }
        return escaped
    }

    static func exportPackage(
        studySet: StudySet,
        mediaStore: MediaStore = .shared
    ) throws -> Data {
        var mediaBlobs: [String: Data] = [:]
        var cardPayloads: [YanDeckCardPayload] = []

        for card in studySet.sortedCards {
            for fileName in card.referencedMediaFiles {
                if mediaBlobs[fileName] == nil {
                    guard let data = mediaStore.readMediaData(fileName: fileName) else { throw TransferError.media }
                    mediaBlobs[fileName] = data
                }
            }

            cardPayloads.append(
                YanDeckCardPayload(
                    term: card.term,
                    definition: card.definition,
                    notes: card.notes,
                    sortOrder: card.sortOrder,
                    isStarred: card.isStarred,
                    frontImageFile: card.frontImageFile,
                    backImageFile: card.backImageFile,
                    customAudioFile: card.customAudioFile,
                    occlusions: card.occlusions,
                    masteryRaw: card.masteryRaw,
                    srsRepetition: card.srsRepetition,
                    srsIntervalDays: card.srsIntervalDays,
                    srsEaseFactor: card.srsEaseFactor,
                    nextReviewAt: card.nextReviewAt,
                    fsrsStability: card.fsrsStability,
                    fsrsDifficulty: card.fsrsDifficulty,
                    lastReviewedAt: card.lastReviewedAt,
                    phoneticOrMorphology: card.phoneticOrMorphology,
                    isDraft: card.isDraft, abbreviation: card.abbreviation, source: card.source,
                    introducedAt: card.introducedAt, history: card.history,
                    choiceAttempts: card.choiceAttempts, choiceMisses: card.choiceMisses,
                    choicePending: card.choicePending
                )
            )
        }

        let archive = YanDeckArchivePayload(
            formatVersion: 2,
            exportedAt: Date(),
            title: studySet.title,
            summary: studySet.summary,
            frontLang: studySet.frontLang,
            backLang: studySet.backLang,
            tagNames: studySet.tags.map(\.name),
            cards: cardPayloads,
            mediaBlobs: mediaBlobs, course: studySet.folder?.name
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let jsonData = try encoder.encode(archive)
        return try (jsonData as NSData).compressed(using: .zlib) as Data
    }

    @discardableResult
    static func unpack(_ data: Data) throws -> YanDeckArchivePayload {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let json = (try? (data as NSData).decompressed(using: .zlib) as Data) ?? data
        guard let archive = try? decoder.decode(YanDeckArchivePayload.self, from: json),
              (1...2).contains(archive.formatVersion) else { throw DeckPackageError.invalidArchive }
        return archive
    }

    @discardableResult
    static func importPackage(
        _ data: Data,
        into context: ModelContext,
        mediaStore: MediaStore = .shared
    ) throws -> StudySet {
        let archive = try unpack(data)
        var remappedNames: [String: String] = [:]
        var committed = false
        defer {
            if !committed {
                context.rollback()
                for name in remappedNames.values { mediaStore.deleteMedia(fileName: name) }
            }
        }
        for card in archive.cards {
            for name in [card.frontImageFile, card.backImageFile, card.customAudioFile].compactMap({ $0 }) {
                if remappedNames[name] != nil { continue }
                guard let blob = archive.mediaBlobs[name] else { throw TransferError.media }
                remappedNames[name] = try name == card.customAudioFile
                    ? mediaStore.saveAudioData(blob) : mediaStore.saveImageData(blob)
            }
        }
        let existingTags = (try? context.fetch(FetchDescriptor<Tag>())) ?? []
        var linkedTags: [Tag] = []
        for tagName in archive.tagNames {
            if let existing = existingTags.first(where: { $0.name == tagName }) {
                linkedTags.append(existing)
            } else {
                let newTag = Tag(name: tagName)
                context.insert(newTag)
                linkedTags.append(newTag)
            }
        }

        let newSet = StudySet(
            title: archive.title,
            summary: archive.summary,
            frontLang: archive.frontLang,
            backLang: archive.backLang,
            tags: linkedTags
        )
        newSet.inToday = false
        if let course = archive.course, !course.isEmpty {
            let folders = try context.fetch(FetchDescriptor<Folder>())
            newSet.folder = folders.first { $0.name == course } ?? Folder(name: course)
        }
        context.insert(newSet)

        for payload in archive.cards {
            let card = Flashcard(
                term: payload.term,
                definition: payload.definition,
                notes: payload.notes,
                sortOrder: payload.sortOrder,
                isStarred: payload.isStarred,
                frontImageFile: payload.frontImageFile.flatMap { remappedNames[$0] },
                backImageFile: payload.backImageFile.flatMap { remappedNames[$0] },
                customAudioFile: payload.customAudioFile.flatMap { remappedNames[$0] },
                occlusions: payload.occlusions,
                mastery: MasteryLevel(rawValue: payload.masteryRaw) ?? .unlearned,
                srsRepetition: payload.srsRepetition,
                srsIntervalDays: payload.srsIntervalDays,
                srsEaseFactor: payload.srsEaseFactor,
                nextReviewAt: payload.nextReviewAt,
                fsrsStability: payload.fsrsStability ?? payload.srsIntervalDays,
                fsrsDifficulty: payload.fsrsDifficulty ?? 5.0,
                lastReviewedAt: payload.lastReviewedAt,
                phoneticOrMorphology: payload.phoneticOrMorphology ?? "",
                studySet: newSet
            )
            card.source = payload.source ?? ""
            card.abbreviation = payload.abbreviation ?? ""
            card.introducedAt = payload.introducedAt
            card.history = payload.history
            card.choiceAttempts = payload.choiceAttempts ?? 0
            card.choiceMisses = payload.choiceMisses ?? 0
            card.choicePending = payload.choicePending ?? false
            card.restoredRecordCount = card.records.count
            card.isDraft = payload.isDraft ?? !card.hasAnswer
            context.insert(card)
        }

        try context.save()
        committed = true
        return newSet
    }
}

struct YanDeckBinaryDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.yanDeckPackage, .data] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct CSVTextDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText, .plainText] }
    var text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        if let raw = configuration.file.regularFileContents,
           let str = String(data: raw, encoding: .utf8) {
            self.text = str
        } else {
            self.text = ""
        }
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
