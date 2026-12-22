import SwiftUI
import SwiftData

@main
struct YanDeckApp: App {
    let modelContainer: ModelContainer

    init() {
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
        }
        #endif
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
        }
        .modelContainer(modelContainer)
    }
}
