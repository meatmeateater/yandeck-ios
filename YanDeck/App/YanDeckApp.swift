import SwiftUI
import TipKit
import SwiftData

@main
struct YanDeckApp: App {
    @AppStorage(AppLanguage.key) private var language = AppLanguage.system
    let modelContainer: ModelContainer

    init() {
        var tipOptions: [Tips.ConfigurationOption] = [.displayFrequency(.immediate)]
        let schema = Schema([
            Folder.self,
            Tag.self,
            StudySet.self,
            Flashcard.self,
            StudySession.self,
            SavedRound.self
        ])
        var storeName = "Family"
        #if DEBUG && targetEnvironment(simulator)
        if let token = ProcessInfo.processInfo.environment["YAN_TEST_STORE"], UUID(uuidString: token) != nil {
            storeName = "UITest-" + token
            tipOptions.append(.datastoreLocation(.url(URL.temporaryDirectory.appending(path: storeName + ".tips"))))
        }
        #endif
        try? Tips.configure(tipOptions)
        let configuration = ModelConfiguration(
            storeName,
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .none
        )
        do {
            self.modelContainer = try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("無法初始化 YanDeck SwiftData 容器：\(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(\.locale, language.locale)
        }
        .modelContainer(modelContainer)
    }
}
