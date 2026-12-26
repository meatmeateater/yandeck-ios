import Foundation

enum AppLanguage: String {
    case system, traditionalChinese = "zh-Hant", english = "en"

    static let key: String = {
        #if DEBUG && targetEnvironment(simulator)
        if let token = ProcessInfo.processInfo.environment["YAN_TEST_STORE"], UUID(uuidString: token) != nil {
            return "yandeck.interfaceLanguage." + token
        }
        #endif
        return "yandeck.interfaceLanguage"
    }()

    static var current: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system
    }

    var locale: Locale {
        self == .system ? .autoupdatingCurrent : Locale(identifier: rawValue)
    }

    // Preformatted Foundation strings don't inherit SwiftUI's environment.
    var bundle: Bundle {
        switch self {
        case .system: return .main
        case .english: return Self.en
        case .traditionalChinese: return Self.zh
        }
    }

    private static let en = localizedBundle(.english)
    private static let zh = localizedBundle(.traditionalChinese)

    private static func localizedBundle(_ language: AppLanguage) -> Bundle {
        guard let url = Bundle.main.url(forResource: language.rawValue, withExtension: "lproj"),
              let bundle = Bundle(url: url) else { return .main }
        return bundle
    }
}
