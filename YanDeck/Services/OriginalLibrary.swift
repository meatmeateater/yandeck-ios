import Foundation
import SwiftData

enum OriginalLibrary {
    static let sample = "biology-demo"
    static let packs = [CuratedPackInfo(id: sample, title: StarterDeckSeeder.sampleName,
                                        subtitle: "生物圖卡與英文示例", category: "示範學習庫",
                                        cardCount: 6, tags: [], accentHex: "#C85278")] +
        CuratedDeckCatalog.allPacks.reversed()
    static let total = packs.reduce(0) { $0 + $1.cardCount }

    @MainActor
    static func install(_ context: ModelContext, restore: Bool = false,
                        store: MediaStore = .shared, defaults: UserDefaults = .standard) throws {
        let key = "family.originalPacks.v1." + (context.container.configurations.first?.name ?? "Family")
        guard restore || !defaults.bool(forKey: key) else { return }
        let sets = try context.fetch(FetchDescriptor<StudySet>())
        try store.trackingImport {
            try context.persist {
                for pack in packs where !sets.contains(where: { $0.catalogID == pack.id || $0.title == pack.title }) {
                    let deck = try pack.id == sample
                        ? StarterDeckSeeder.makeSample(context: context, mediaStore: store)
                        : CuratedDeckCatalog.importPack(id: pack.id, into: context, mediaStore: store, saveAfterImport: false)
                    deck.catalogID = pack.id
                    deck.inToday = false
                    deck.updatedAt = .distantPast
                }
            }
        }
        defaults.set(true, forKey: key)
    }
}
