import XCTest

@MainActor
final class FamilyFlowTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("操作測試使用模擬器的獨立資料庫。")
        #else
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["YAN_TEST_STORE"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(zh-Hant)", "-AppleLocale", "zh_TW", "-yandeck.fsrs.dailyNewLimit", "4"]
        app.launch()
        #endif
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[id].firstMatch
        XCTAssertTrue(button.exists || button.waitForExistence(timeout: 12), "找不到 \(id)", file: file, line: line)
        button.tap()
    }

    private func snap(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.lifetime = .keepAlways
        image.name = name
        add(image)
    }

    private func field(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testLoginStaysOpenAndAcceptsInput() throws {
        tap("settings")
        let login = app.buttons["openLogin"].firstMatch
        guard login.waitForExistence(timeout: 5) else {
            if app.staticTexts["尚未設定雲端例句。仍可離線收字與複習。"].exists || app.buttons["登出"].exists {
                throw XCTSkip("Requires a configured, signed-out simulator.")
            }
            return XCTFail("Missing sign-in entry")
        }
        for _ in 0..<2 {
            XCTAssertTrue(login.wait(for: \.isHittable, toEqual: true, timeout: 8))
            login.tap()
            let email = app.textFields["電子郵件"]
            XCTAssertTrue(email.waitForExistence(timeout: 5))
            email.tap()
            email.typeText("reader@example.invalid")
            let password = app.secureTextFields["密碼"]
            XCTAssertTrue(password.waitForExistence(timeout: 5))
            password.tap()
            password.typeText("fixture")
            XCTAssertEqual(email.value as? String, "reader@example.invalid")
            XCTAssertTrue(app.buttons["submitLogin"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
            tap("closeExample")
            XCTAssertTrue(app.navigationBars["複習設定"].waitForExistence(timeout: 5))
        }
    }

    func testCardsAndResumingAfterTermination() {
        snap("01-today")
        tap("library")
        tap("sample")
        tap("deck.物理治療 · 關節動作")
        XCTAssertTrue(app.buttons["browse"].waitForExistence(timeout: 12))
        snap("02-deck")
        tap("browse")
        let face = app.buttons["face"].firstMatch
        XCTAssertTrue(face.waitForExistence(timeout: 12))
        XCTAssertTrue(face.label.contains("range of motion"), face.label)
        face.tap()
        XCTAssertTrue(face.label.contains("關節活動度"), face.label)
        snap("03-flipped")
        face.swipeLeft()
        XCTAssertTrue(face.label.contains("shoulder abduction"), face.label)
        tap("star.shoulder abduction")
        face.swipeRight()
        XCTAssertTrue(face.label.contains("range of motion"), face.label)
        tap("closeBrowse")
        app.navigationBars.buttons.firstMatch.tap()
        tap("today")
        snap("04-home")
        tap("start")
        tap("seen")
        tap("pause")
        XCTAssertTrue(app.buttons["start"].waitForExistence(timeout: 12))
        app.terminate()
        app.launch()
        tap("start")
        XCTAssertTrue(face.waitForExistence(timeout: 12))
        XCTAssertTrue(face.label.contains("shoulder abduction"), face.label)
        for _ in 0..<3 { tap("seen") }
        snap("05-recall")
        XCTAssertFalse(face.label.contains("關節活動度"))
        tap("hint")
        XCTAssertFalse(app.buttons["remember"].exists)
        app.terminate()
        app.launch()
        tap("start")
        tap("again")
        for _ in 0..<4 { tap("reveal"); tap("remember") }
        XCTAssertTrue(app.staticTexts["finished"].waitForExistence(timeout: 12))
        snap("06-summary")
        tap("finish")
        XCTAssertFalse(app.buttons["start"].exists)
        tap("library")
        tap("onlyStar")
        XCTAssertTrue(app.buttons["edit.shoulder abduction"].waitForExistence(timeout: 12))
    }

    func testManualDraftThenConfirm() {
        tap("collect")
        let term = field("term")
        XCTAssertTrue(term.waitForExistence(timeout: 12))
        snap("07-capture")
        term.tap()
        term.typeText("ROM")
        tap("draft")
        snap("08-after-draft")
        let draft = app.buttons["draftList"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["start"].exists)
        draft.tap()
        tap("edit.ROM")
        let meaning = field("meaning")
        XCTAssertTrue(meaning.waitForExistence(timeout: 12))
        meaning.tap()
        meaning.typeText("range of motion")
        tap("confirm")
        app.navigationBars.buttons.firstMatch.tap()
        tap("start")
        tap("seen")
        tap("finish")
        XCTAssertFalse(app.buttons["start"].exists)
    }

    func testLecturePhraseAndBatchList() {
        tap("collect")
        tap("拍照／原文")
        let text = field("sourceText")
        XCTAssertTrue(text.waitForExistence(timeout: 12))
        text.tap()
        text.typeText("range of motion ROM")
        if app.buttons["收起鍵盤"].exists { app.buttons["收起鍵盤"].tap() }
        tap("token.0")
        tap("token.2")
        snap("09-phrase")
        XCTAssertEqual(field("term").value as? String, "range of motion")
        tap("draft")
        tap("token.3")
        XCTAssertEqual(field("term").value as? String, "ROM")
        tap("draft")
        tap("closeCapture")
        tap("collect")
        tap("貼詞表")
        let list = field("listInput")
        XCTAssertTrue(list.waitForExistence(timeout: 12))
        list.tap()
        list.typeText("one,first\ntwo,second\none,first")
        if app.buttons["收起鍵盤"].exists { app.buttons["收起鍵盤"].tap() }
        snap("10-batch")
        XCTAssertTrue(app.buttons["saveList"].label.contains("2"))
        tap("saveList")
        tap("start")
        tap("seen")
        tap("seen")
        tap("finish")
        tap("library")
        let search = field("search")
        XCTAssertTrue(search.waitForExistence(timeout: 12))
        search.tap()
        search.typeText("motion")
        XCTAssertTrue(app.buttons["edit.range of motion"].waitForExistence(timeout: 12))
    }

    func testQuizPersistedMissAndRepeatReview() {
        tap("collect")
        tap("貼詞表")
        let input = field("listInput")
        XCTAssertTrue(input.waitForExistence(timeout: 12))
        input.tap()
        input.typeText("one,first\ntwo,second")
        tap("saveList")
        tap("start")
        tap("seen")
        tap("seen")
        tap("repeatRound")
        for _ in 0..<2 { tap("reveal"); tap("remember") }
        tap("finish")
        XCTAssertFalse(app.buttons["start"].exists)
        tap("quiz")
        let prompt = app.staticTexts["quizTerm"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 12))
        let first = prompt.label
        let correct = first == "one" ? "first" : "second"
        let other = first == "one" ? "second" : "first"
        snap("11-quiz")
        tap("option." + other)
        tap("nextChoice")
        tap("option." + other)
        tap("nextChoice")
        XCTAssertTrue(app.staticTexts["quizMissed"].waitForExistence(timeout: 12))
        tap("retryQuiz")
        XCTAssertEqual(prompt.label, first)
        tap("option." + other)
        tap("nextChoice")
        tap("closeQuiz")
        app.terminate()
        app.launch()
        tap("library")
        tap("deck.我的單字")
        tap("onlyWrong")
        XCTAssertTrue(prompt.waitForExistence(timeout: 12))
        XCTAssertEqual(prompt.label, first)
        tap("option." + correct)
        tap("nextChoice")
        XCTAssertTrue(app.staticTexts["quizPassed"].waitForExistence(timeout: 12))
        tap("closeQuiz")
        XCTAssertTrue(app.buttons["browse"].waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["onlyWrong"].exists)
        for _ in 0..<3 {
            tap("edit.one")
            let bar = app.navigationBars["編輯詞卡"]
            XCTAssertTrue(bar.waitForExistence(timeout: 12))
            let top = bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let bottom = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
            top.press(forDuration: 0.06, thenDragTo: bottom)
            XCTAssertTrue(bar.waitForNonExistence(timeout: 5))
        }
    }

    func testOriginalPackAndPicturePrompt() {
        tap("library")
        let originals = app.buttons.matching(NSPredicate(format: "label CONTAINS '原版教材'")).firstMatch
        XCTAssertTrue(originals.waitForExistence(timeout: 12))
        originals.tap()
        tap("deck.生物細胞與高頻單字（示範組）")
        tap("星號")
        tap("browse")
        let face = app.buttons["face"].firstMatch
        XCTAssertTrue(face.waitForExistence(timeout: 12))
        XCTAssertTrue(face.label.contains("Mitochondria"))
        snap("12-biology")
        tap("closeBrowse")
        tap("quiz")
        XCTAssertTrue(field("quizImage").waitForExistence(timeout: 12))
        snap("13-picture-quiz")
        tap("closeQuiz")
    }
    func testLanguageInReviewSettings() {
        tap("collect")
        let term = field("term")
        term.tap()
        term.typeText("invoice")
        tap("draft")
        XCTAssertTrue(app.buttons["draftList"].waitForExistence(timeout: 10))
        tap("settings")
        tap("English")
        XCTAssertTrue(app.navigationBars["Review settings"].waitForExistence(timeout: 5))
        snap("20-language-settings")
        tap("Done")
        XCTAssertTrue(app.buttons["draftList"].label.contains("1 card to check"))
        XCTAssertTrue(app.staticTexts["Today"].exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 10))
        tap("draftList")
        tap("edit.invoice")
        XCTAssertEqual(field("term").value as? String, "invoice")
        XCTAssertEqual(app.buttons["example"].label, "AI Example")
        app.terminate()
        app.launch()
        tap("settings")
        tap("繁體中文")
        XCTAssertTrue(app.navigationBars["複習設定"].waitForExistence(timeout: 5))
        tap("跟隨系統")
        tap("完成")
        XCTAssertTrue(app.staticTexts["今日"].waitForExistence(timeout: 5))
    }

    func testEnglishOfflineExampleDismissAndLanguageChange() {
        app.terminate()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 12))
        tap("collect")
        let term = field("term")
        XCTAssertTrue(term.waitForExistence(timeout: 10))
        term.tap()
        term.typeText("invoice")
        if app.buttons["Hide keyboard"].exists { tap("Hide keyboard") }
        XCTAssertEqual(app.buttons["example"].label, "AI Example")
        tap("example")
        XCTAssertTrue(app.navigationBars["AI Example"].waitForExistence(timeout: 10))
        snap("14-english-example")
        tap("closeExample")
        XCTAssertEqual(field("term").value as? String, "invoice")
        tap("draft")
        XCTAssertTrue(app.buttons["draftList"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["draftList"].label.contains("1 card to check"))
        snap("15-english-today")
        app.terminate()
        app.launchArguments = ["-AppleLanguages", "(zh-Hant)", "-AppleLocale", "zh_TW"]
        app.launch()
        tap("draftList")
        tap("edit.invoice")
        XCTAssertTrue(app.navigationBars["編輯詞卡"].waitForExistence(timeout: 10))
        XCTAssertEqual(field("term").value as? String, "invoice")
    }

    func testLongTextAcrossExpandedRows() {
        tap("collect")
        tap("拍照／原文")
        let source = field("sourceText")
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        source.tap()
        source.typeText("In class we watched a physical therapist measure how far a patient could move her shoulder and record the range of motion.")
        if app.buttons["收起鍵盤"].exists { tap("收起鍵盤") }
        XCTAssertTrue(app.staticTexts["一次收下整個片語"].waitForExistence(timeout: 5))
        snap("16-select-phrase-tip")
        tap("token.19")
        tap("expandWords")
        tap("token.21")
        XCTAssertEqual(field("term").value as? String, "range of motion")
        XCTAssertTrue(app.staticTexts["一次收下整個片語"].waitForNonExistence(timeout: 5))
        snap("16-wrapped-phrase")
        tap("expandWords")
        XCTAssertEqual(field("term").value as? String, "range of motion")
    }
}
