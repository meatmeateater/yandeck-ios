import XCTest
@testable import YanDeck

private final class FixtureURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        var status = 200
        var body = "{}"
        switch url.path {
        case "/auth/v1/token":
            var payload: Any?
            if let data = request.httpBody {
                payload = try? JSONSerialization.jsonObject(with: data)
            } else if let stream = request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                payload = try? JSONSerialization.jsonObject(with: stream)
            }
            if (payload as? [String:Any])?["password"] as? String == "invalid" {
                status = 400
                body = #"{"code":400,"error_code":"invalid_credentials","msg":"Invalid login credentials"}"#
            } else {
                body = """
                {"access_token":"fixture","token_type":"bearer","expires_in":3600,
                 "expires_at":\(Int(Date().timeIntervalSince1970)+3600),"refresh_token":"test-only",
                 "user":{"id":"11111111-1111-1111-1111-111111111111","aud":"authenticated",
                 "email":"reader@example.invalid","created_at":"2026-01-01T00:00:00Z","updated_at":"2026-01-01T00:00:00Z"}}
                """
            }
        case "/auth/v1/logout": status = 204
        case "/functions/v1/example":
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
            body = #"{"sentence":"Please send an invoice.","hint":"請寄發票。"}"#
        default: XCTFail("Unexpected URL"); status = 404
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status,
            httpVersion: nil, headerFields: ["Content-Type":"application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

final class ExampleTests: XCTestCase {
    private var draft: ExampleDraft { .init(term: "invoice", meaning: nil, language: "zh-Hant") }

    func testConfigurationAndConsent() throws {
        XCTAssertNil(CloudConfiguration(project: "", key: ""))
        XCTAssertNil(CloudConfiguration(project: String(repeating: "a", count: 20), key: "sb_secret_not_a_real_key"))
        let config = try XCTUnwrap(CloudConfiguration(project: String(repeating: "a", count: 20),
                                                       key: "sb_publishable_test_only"))
        let request = try draft.request(configuration: config, token: "sample")
        XCTAssertEqual(request.timeoutInterval, 10)
        let payload = try JSONDecoder().decode([String:String].self, from: XCTUnwrap(request.httpBody))
        XCTAssertEqual(payload, ["term":"invoice","language":"zh-Hant"])
        XCTAssertFalse(ExampleDraft(term: "123", meaning: nil, language: "en").valid)
        XCTAssertFalse(ExampleDraft(term: "word", meaning: String(repeating: "x", count: 161), language: "en").valid)
    }

    func testResponsesAndPreservation() throws {
        for pair: (Int, ExampleFailure) in [(401,.expired), (429,.limit), (500,.unavailable), (200,.unavailable)] {
            XCTAssertThrowsError(try draft.result(Data(), status: pair.0)) {
                XCTAssertEqual($0 as? ExampleFailure, pair.1)
            }
        }
        let wrong = Data(#"{"sentence":"Not the word.","hint":"wrong"}"#.utf8)
        XCTAssertThrowsError(try draft.result(wrong, status: 200))
        XCTAssertEqual(ExampleDraft.append("  example ", to: "原句\n註解"), "原句\n註解\nexample")
        XCTAssertEqual(ExampleDraft.append("  ", to: "原句"), "原句")
    }

    @MainActor
    func testAuthLifecycleUsingSDKWithInterceptedTransport() async throws {
        let urlConfig = URLSessionConfiguration.ephemeral
        urlConfig.protocolClasses = [FixtureURLProtocol.self]
        let session = URLSession(configuration: urlConfig)
        let ref = String(UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(20))
        let config = try XCTUnwrap(CloudConfiguration(project: ref, key: "sb_publishable_test_only"))
        let service = ExampleService(configuration: config, session: session)
        let email = "reader@example.invalid"
        do {
            try await service.login(email, password: "invalid")
            XCTFail("Unexpected login")
        } catch { XCTAssertEqual(error as? ExampleFailure, .login) }
        XCTAssertNil(service.email)
        try await service.login(email, password: "fixture")
        XCTAssertEqual(service.email, email)
        let reopened = ExampleService(configuration: config, session: session)
        XCTAssertEqual(reopened.email, email)
        let answer = try await reopened.generate(draft)
        XCTAssertEqual(answer, "Please send an invoice.\n請寄發票。")
        await reopened.logout()
        XCTAssertNil(ExampleService(configuration: config, session: session).email)
        do {
            _ = try await reopened.generate(draft)
            XCTFail("Guest access")
        } catch { XCTAssertEqual(error as? ExampleFailure, .expired) }
    }
}
