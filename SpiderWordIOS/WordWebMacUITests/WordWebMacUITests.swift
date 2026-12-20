import XCTest

@MainActor
final class WordWebMacUITests: XCTestCase {
    private let app = XCUIApplication()

    private var window: XCUIElement { app.windows.firstMatch }

    override func setUpWithError() throws {
        continueAfterFailure = false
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

    func testKeyboardNavigationSearchAndSavedMark() throws {
        try launch(words: [], nodes: [2108])
        assertText("apple", in: "wordnet.current")
        attachWindow("词网探索")

        window.typeKey(.upArrow, modifierFlags: [])
        window.typeKey(.return, modifierFlags: [])
        assertText("cider", in: "wordnet.current")
        window.typeKey(.escape, modifierFlags: [])
        assertText("apple", in: "wordnet.current")

        window.typeKey("f", modifierFlags: .command)
        let field = app.textFields["wordnet.searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        for id in ["wordnet.searchInputMode", "wordnet.searchKey.a", "wordnet.searchConfirm", "wordnet.searchDelete"] {
            XCTAssertFalse(element(id).exists, id)
        }
        click("wordnet.searchClose")
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        window.typeKey("f", modifierFlags: .command)
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        window.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        // The workspace should receive its single-key shortcuts again after dismissal.
        window.typeKey("/", modifierFlags: [])
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        // Typing immediately checks that Find placed the insertion point in the field.
        window.typeText("cat")
        XCTAssertEqual(field.value as? String, "cat")
        let noun = element("wordnet.searchResult.254")
        let verb = element("wordnet.searchResult.255")
        XCTAssertTrue(noun.isSelected)
        window.typeKey(.downArrow, modifierFlags: [])
        XCTAssertTrue(verb.isSelected)
        window.typeKey(.upArrow, modifierFlags: [])
        XCTAssertTrue(noun.isSelected)
        window.typeKey(.return, modifierFlags: [])
        assertText("cat", in: "wordnet.current")

        click("wordnet.current")
        assertText("cat", in: "wordnet.detailWord")
        click("wordnet.mark")
        click("wordnet.detailDone")
        assertText("已标记", in: "wordnet.current")

        app.terminate()
        app.launchArguments = ["-wordnet-chinese", "false"]
        app.launch()
        app.activate()
        assertText("cat", in: "wordnet.current")
        assertText("已标记", in: "wordnet.current")
    }

    func testCompletedRoundReviewAndQuiz() throws {
        // An existing completed round in the bundled dictionary's node order.
        let words = [1033, 140, 229, 94, 596, 941, 399, 408, 152, 105, 901, 318,
                     280, 771, 548, 332, 317, 252, 830, 718, 345, 284, 979, 701]
        let nodes = [2108, 254, 448, 149, 1205, 1933, 806, 823, 282, 178, 1852, 636,
                     546, 1586, 1107, 662, 635, 499, 1724, 1474, 695, 555, 2004, 1435]
        try launch(words: words, nodes: nodes)
        click("wordnet.review")
        assertText("cat", in: "wordnet.trail.node.1")
        window.typeKey(.rightArrow, modifierFlags: [])
        click("wordnet.trail.details")
        assertText("cat", in: "wordnet.detailWord")
        click("wordnet.detailDone")

        click("wordnet.trail.startQuiz")
        assertText("0 / 6", in: "wordnet.quiz.progress")
        window.typeKey(.return, modifierFlags: [])
        assertText("1 / 6", in: "wordnet.quiz.progress")
        click("wordnet.quiz.submit")
        XCTAssertTrue(element("wordnet.quiz.retry").waitForExistence(timeout: 5))
        attachWindow("测验结果")
        click("wordnet.quiz.details")
        XCTAssertTrue(element("wordnet.detailWord").waitForExistence(timeout: 5))
        click("wordnet.detailDone")
        click("wordnet.quiz.retry")
        assertText("0 / 6", in: "wordnet.quiz.progress")
    }

    private func launch(words: [Int], nodes: [Int]) throws {
        let round: [String: Any] = [
            "id": try XCTUnwrap(nodes.last), "start": try XCTUnwrap(nodes.first),
            "mode": "out", "words": words, "trail": nodes.map { ["id": $0, "breakBefore": false] as [String: Any] }
        ]
        let data = try JSONSerialization.data(withJSONObject: round)
        // The defaults argument domain parses a quoted property-list string.
        let quotedRound = try JSONEncoder().encode(String(decoding: data, as: UTF8.self))
        app.launchArguments = ["-wordnet-study-round", String(decoding: quotedRound, as: UTF8.self),
                               "-wordnet-chinese", "false"]
        app.launch()
        app.activate()
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        XCTAssertTrue(element("wordnet.current").waitForExistence(timeout: 25))
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func click(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let control = element(id)
        XCTAssertTrue(control.waitForExistence(timeout: 5), id, file: file, line: line)
        control.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click()
    }

    private func assertText(_ text: String, in id: String, file: StaticString = #filePath, line: UInt = #line) {
        let control = element(id)
        XCTAssertTrue(control.waitForExistence(timeout: 25), id, file: file, line: line)
        let strings = [control.title, control.label, control.value as? String ?? ""]
        XCTAssertTrue(strings.contains { $0.contains(text) }, "\(id): \(strings)", file: file, line: line)
    }

    private func attachWindow(_ name: String) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
