import Foundation
import Auth
import Observation

struct CloudConfiguration {
    let base: URL
    let key: String

    init?(project: String, key: String) {
        guard project.range(of: "^[a-z0-9]{20}$", options: .regularExpression) != nil,
              key.hasPrefix("sb_publishable_"), key.count > 20,
              let base = URL(string: "https://\(project).supabase.co") else { return nil }
        self.base = base
        self.key = key
    }

    static var current: Self? {
        let info = Bundle.main.infoDictionary
        return Self(project: info?["SupabaseProject"] as? String ?? "",
                    key: info?["SupabasePublishableKey"] as? String ?? "")
    }
}

enum ExampleFailure: Error, Equatable {
    case setup, login, expired, limit, unavailable, invalid, offline

    var message: String {
        switch self {
        case .setup: String(localized: "尚未設定雲端例句。仍可離線收字與複習。", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)
        case .login: String(localized: "無法登入，請確認電子郵件及密碼。", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)
        case .expired: String(localized: "登入已失效，請重新登入。", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)
        case .limit: String(localized: "已達使用上限，請稍後再試或明天再來。", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)
        case .unavailable: String(localized: "暫時無法取得例句。仍可儲存詞卡。", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)
        case .invalid: String(localized: "請使用 80 字元以內的英文詞或片語，附上的意思限 160 字元。", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)
        case .offline: String(localized: "連線失敗或逾時。仍可離線儲存詞卡。", bundle: AppLanguage.current.bundle, locale: AppLanguage.current.locale)
        }
    }
}

struct ExampleDraft: Codable, Equatable {
    let term: String
    let meaning: String?
    let language: String

    var valid: Bool {
        !term.clean.isEmpty && term.utf16.count <= 80 && term.range(of: "[a-zA-Z]", options: .regularExpression) != nil
            && !term.contains(where: \.isNewline) && (meaning?.utf16.count ?? 0) <= 160
    }

    static func append(_ text: String, to note: String) -> String {
        guard !text.clean.isEmpty else { return note }
        return note.isEmpty ? text.clean : note + "\n" + text.clean
    }

    func request(configuration: CloudConfiguration, token: String) throws -> URLRequest {
        guard valid else { throw ExampleFailure.invalid }
        var r = URLRequest(url: configuration.base.appending(path: "functions/v1/example"),
                           cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue(configuration.key, forHTTPHeaderField: "apikey")
        r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        r.httpBody = try JSONEncoder().encode(self)
        return r
    }

    func result(_ data: Data, status: Int) throws -> String {
        switch status {
        case 401, 403: throw ExampleFailure.expired
        case 429: throw ExampleFailure.limit
        case 400: throw ExampleFailure.invalid
        case 200: break
        default: throw ExampleFailure.unavailable
        }
        struct Output: Decodable { let sentence, hint: String }
        guard let output = try? JSONDecoder().decode(Output.self, from: data),
              output.sentence.localizedCaseInsensitiveContains(term),
              !output.hint.clean.isEmpty, output.hint.count <= 300, output.sentence.count <= 300 else {
            throw ExampleFailure.unavailable
        }
        return output.sentence.clean + "\n" + output.hint.clean
    }
}

@MainActor @Observable
final class ExampleService {
    static let shared = ExampleService(configuration: .current)
    private let configuration: CloudConfiguration?
    private let client: AuthClient?
    private let session: URLSession
    private(set) var email: String?
    private(set) var busy = false
    var configured: Bool { configuration != nil }

    init(configuration: CloudConfiguration?, session: URLSession = URLSession(configuration: .ephemeral),
         storage: any AuthLocalStorage = KeychainLocalStorage(service: "com.yandeck.family.examples")) {
        self.configuration = configuration
        self.session = session
        guard let configuration else { client = nil; return }
        let auth = AuthClient(configuration: .init(
            url: configuration.base.appending(path: "auth/v1"),
            headers: ["apikey": configuration.key],
            storageKey: "session-" + (configuration.base.host ?? ""),
            localStorage: storage,
            fetch: { request in
                var r = request
                r.timeoutInterval = 10
                return try await session.data(for: r)
            },
            autoRefreshToken: false, emitLocalSessionAsInitialSession: true))
        client = auth
        email = auth.currentUser?.email
    }

    func login(_ address: String, password: String) async throws {
        guard let client else { throw ExampleFailure.setup }
        guard !busy else { throw ExampleFailure.limit }
        busy = true
        defer { busy = false }
        do {
            let result = try await client.signIn(email: address.clean, password: password)
            email = result.user.email ?? address.clean
        } catch let error as AuthError {
            if case let .api(_, _, _, response) = error, response.statusCode == 429 { throw ExampleFailure.limit }
            throw ExampleFailure.login
        } catch { throw ExampleFailure.offline }
    }

    func logout() async {
        guard !busy else { return }
        busy = true
        email = nil
        // Supabase removes the Keychain session locally before attempting remote revocation.
        try? await client?.signOut(scope: .local)
        busy = false
    }

    func generate(_ draft: ExampleDraft) async throws -> String {
        guard let client, let configuration else { throw ExampleFailure.setup }
        guard email != nil else { throw ExampleFailure.expired }
        guard !busy else { throw ExampleFailure.limit }
        busy = true
        defer { busy = false }
        do {
            let token = try await client.session.accessToken
            try Task.checkCancellation()
            let request = try draft.request(configuration: configuration, token: token)
            let (data, response) = try await session.data(for: request)
            try Task.checkCancellation()
            return try draft.result(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let error as ExampleFailure {
            if error == .expired { email = nil; try? await client.signOut(scope: .local) }
            throw error
        } catch is AuthError {
            email = nil
            try? await client.signOut(scope: .local)
            throw ExampleFailure.expired
        } catch { throw ExampleFailure.offline }
    }
}
