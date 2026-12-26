import XCTest

@MainActor
final class VocabularyUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUpWithError() throws {
        continueAfterFailure = false
        #if os(iOS)
        XCUIDevice.shared.orientation = .portrait
        #endif
        app.launchEnvironment["SPIDERWORD_TEST_DEFAULTS"] = UUID().uuidString
        addTeardownBlock { @MainActor in
            self.app.terminate()
            self.app.launchArguments = []
            self.app.launchEnvironment["SPIDERWORD_RESET_TEST_DEFAULTS"] = "1"
            self.app.launch()
            XCTAssertTrue(self.element("wordnet.current").waitForExistence(timeout: 25))
            self.app.terminate()
        }
    }

    func testHistoryPreservesUnfinishedAnswers() {
        launch()
        #if os(macOS)
        let window = app.windows.firstMatch
        window.typeKey("v", modifierFlags: [])
        assertText("1 / 49", in: "wordnet.vocabulary.progress")
        window.typeKey("e", modifierFlags: [])
        assertText("2 / 49", in: "wordnet.vocabulary.progress")
        window.typeKey("q", modifierFlags: [])
        assertText("3 / 49", in: "wordnet.vocabulary.progress")
        window.typeKey("b", modifierFlags: [])
        assertText("2 / 49", in: "wordnet.vocabulary.progress")
        window.typeKey("a", modifierFlags: [])
        #else
        activate("wordnet.vocabulary.open")
        activate("wordnet.vocabulary.word.0")
        activate("wordnet.vocabulary.word.1")
        #endif
        assertText("认识 2", in: "wordnet.vocabulary.progress")
        activate("wordnet.vocabulary.history")
        XCTAssertTrue(element("wordnet.vocabulary.historyBack").waitForExistence(timeout: 5))
        XCTAssertFalse(element("wordnet.vocabulary.record.0").exists)
        activate("wordnet.vocabulary.historyBack")
        assertText("认识 2", in: "wordnet.vocabulary.progress")
        XCTAssertTrue(element("wordnet.vocabulary.word.1").isSelected)
        activate("wordnet.vocabulary.exit")
        activate("wordnet.vocabulary.open")
        assertText("认识 0", in: "wordnet.vocabulary.progress")
        activate("wordnet.vocabulary.history")
        XCTAssertTrue(element("wordnet.vocabulary.historyBack").waitForExistence(timeout: 5))
        XCTAssertFalse(element("wordnet.vocabulary.record.0").exists)
    }

    func testVocabularyReviewAndPersistentTrend() throws {
        // Start mid-trail to check that testing does not reset the study round.
        let round = #"{"id":254,"start":2108,"mode":"out","words":[140],"trail":[{"id":2108,"breakBefore":false},{"id":254,"breakBefore":false}]}"#
        let quoted = try JSONEncoder().encode(round)
        app.launchArguments = ["-wordnet-study-round", String(decoding: quoted, as: UTF8.self),
                               "-wordnet-chinese", "false"]
        launch()
        assertText("cat", in: "wordnet.current")
        activate("wordnet.vocabulary.open")
        assertText("1 / 49", in: "wordnet.vocabulary.progress")
        activate("wordnet.vocabulary.known")
        assertText("2 / 49", in: "wordnet.vocabulary.progress")
        attachWindow("词汇量测试第一轮")
        activate("wordnet.vocabulary.next")
        assertText("1 / 98", in: "wordnet.vocabulary.progress")
        activate("wordnet.vocabulary.known")
        assertText("2 / 98", in: "wordnet.vocabulary.progress")
        activate("wordnet.vocabulary.next")
        // The first band has 32 second-round samples. One recognized word gives 1,000 / 32.
        assertText("31 词", in: "wordnet.vocabulary.estimate")
        XCTAssertTrue(element("wordnet.vocabulary.trend").waitForExistence(timeout: 5))
        attachWindow("词汇量结果")

        let first = element("wordnet.vocabulary.review.0")
        #if os(macOS)
        app.windows.firstMatch.typeKey(.downArrow, modifierFlags: [])
        #else
        activate("wordnet.vocabulary.review")
        #endif
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(first.isSelected)
        activate("wordnet.mark")
        XCTAssertTrue(element("wordnet.mark").isSelected)
        activate("wordnet.vocabulary.details")
        XCTAssertTrue(element("wordnet.detailWord").waitForExistence(timeout: 5))
        activate("wordnet.detailDone")
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(first.isSelected)
        attachWindow("词汇量测试词回顾")
        activate("wordnet.vocabulary.exit")
        assertText("cat", in: "wordnet.current")
        assertText("1 / 24", in: "wordnet.progress")

        // A zero estimate is still a completed test and must add a second point.
        activate("wordnet.vocabulary.open")
        activate("wordnet.vocabulary.next")
        assertText("1 / 98", in: "wordnet.vocabulary.progress")
        activate("wordnet.vocabulary.next")
        assertText("0 词", in: "wordnet.vocabulary.estimate")
        app.terminate()
        app.launchArguments = []
        launch()
        activate("wordnet.vocabulary.open")
        activate("wordnet.vocabulary.history")
        XCTAssertTrue(element("wordnet.vocabulary.trend").waitForExistence(timeout: 5))
        XCTAssertTrue(element("wordnet.vocabulary.record.0").waitForExistence(timeout: 5))
        XCTAssertTrue(element("wordnet.vocabulary.record.1").exists)
        XCTAssertFalse(element("wordnet.vocabulary.record.2").exists)
        attachWindow("重启后的词汇量趋势")
        activate("wordnet.vocabulary.record.1")
        assertText("31 词", in: "wordnet.vocabulary.estimate")
    }

    private func launch() {
        app.launch()
        #if os(macOS)
        app.activate()
        #endif
        XCTAssertTrue(element("wordnet.current").waitForExistence(timeout: 25))
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func activate(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let control = element(id)
        XCTAssertTrue(control.waitForExistence(timeout: 5), id, file: file, line: line)
        #if os(macOS)
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
        #else
        control.tap()
        #endif
    }

    private func assertText(_ text: String, in id: String, file: StaticString = #filePath, line: UInt = #line) {
        let control = element(id)
        XCTAssertTrue(control.waitForExistence(timeout: 5), id, file: file, line: line)
        let strings = [control.title, control.label, control.value as? String ?? ""]
        XCTAssertTrue(strings.contains { $0.contains(text) }, "\(id) \(strings)", file: file, line: line)
    }

    private func attachWindow(_ name: String) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
