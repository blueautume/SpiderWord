import XCTest

@MainActor
final class WordWebUITests: XCTestCase {
    private let app = XCUIApplication()
    private let apple = 2108
    private let cat = 254

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    func testExploreSearchMarkAndRelaunch() throws {
        try launch(words: [], nodes: [apple])
        XCTAssertEqual(element("wordnet.current").label, "apple")
        XCTAssertTrue(app.staticTexts["左摇杆选词"].exists)
        assertNoDirectionalButtons()
        tap("wordnet.branch.0")
        XCTAssertEqual(element("wordnet.current").label, "cider")
        XCTAssertEqual(button("wordnet.speech").label, "朗读 cider")
        tap("wordnet.back")
        XCTAssertEqual(element("wordnet.current").label, "apple")

        tap("wordnet.search")
        let mode = button("wordnet.searchInputMode")
        XCTAssertTrue(mode.waitForExistence(timeout: 6))
        if !button("wordnet.searchKey.c").exists { mode.tap() }
        for letter in ["c", "a", "t"] { tap("wordnet.searchKey.\(letter)") }
        XCTAssertEqual(app.textFields["wordnet.searchField"].value as? String, "cat")
        tap("wordnet.searchDelete")
        XCTAssertEqual(app.textFields["wordnet.searchField"].value as? String, "ca")
        tap("wordnet.searchKey.t")
        tap("wordnet.searchInputMode")
        tap("wordnet.searchConfirm")
        XCTAssertEqual(element("wordnet.current").label, "cat")

        tap("wordnet.details")
        XCTAssertEqual(element("wordnet.detailWord").label, "cat")
        let mark = button("wordnet.mark")
        if mark.isSelected { mark.tap() }
        mark.tap()
        XCTAssertTrue(mark.isSelected)
        tap("wordnet.detail.family")
        XCTAssertTrue(button("wordnet.detail.family").isSelected)
        tap("wordnet.detailDone")
        XCTAssertEqual(element("wordnet.current").value as? String, "已标记")

        tap("wordnet.search")
        let field = app.textFields["wordnet.searchField"]
        field.tap()
        field.typeText("cat")
        XCTAssertEqual(button("wordnet.searchResult.\(cat)").value as? String, "已标记")
        // Searching the same spelling also returns its verb node.
        XCTAssertEqual(button("wordnet.searchResult.255").value as? String, "已标记")
        tap("wordnet.searchClose")
        app.terminate()
        try launch(words: [], nodes: [cat])
        XCTAssertEqual(element("wordnet.current").value as? String, "已标记")
        tap("wordnet.mark")
        XCTAssertNotEqual(element("wordnet.current").value as? String, "已标记")
    }

    func testOfflineSpeechFromWordAndExamples() throws {
        try launch(words: [], nodes: [apple])
        let speech = button("wordnet.speech")
        let slower = button("wordnet.speechSlower")
        let faster = button("wordnet.speechFaster")
        let rate = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "当前语速")).firstMatch
        func currentRateStep() throws -> Int {
            let displayed = try XCTUnwrap(rate.value as? String)
            let number = try XCTUnwrap(displayed.split(separator: " ").first.flatMap { Double($0) })
            return Int((number * 10).rounded())
        }
        let initialRate = try currentRateStep()
        addTeardownBlock { @MainActor in
            if self.app.state != .runningForeground { self.app.activate() }
            let difference = initialRate - (try currentRateStep())
            let adjustment = difference > 0 ? faster : slower
            for _ in 0..<abs(difference) { adjustment.tap() }
            XCTAssertEqual(try currentRateStep(), initialRate)
        }
        for _ in 0..<5 where faster.isEnabled { faster.tap() }
        XCTAssertFalse(faster.isEnabled)

        XCTAssertEqual(speech.label, "朗读 apple")
        speech.tap()
        waitForSpeechToFinish(speech)

        tap("wordnet.details")
        let first = button("wordnet.detail.entry.0")
        let second = button("wordnet.detail.entry.1")
        XCTAssertTrue(first.label.contains("An apple a day keeps the doctor away."))
        XCTAssertTrue(second.label.contains("My mother often bakes apple pies for us."))
        first.tap()
        speech.tap()
        waitForSpeechToFinish(speech)

        for _ in 0..<5 { slower.tap() }
        XCTAssertFalse(slower.isEnabled)
        speech.tap()
        waitForSpeechToFinish(speech)

        speech.tap()
        waitForSpeech(speech, playing: true)
        faster.tap()
        second.tap()
        speech.tap()
        waitForSpeechToFinish(speech)

        speech.tap()
        waitForSpeech(speech, playing: true)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(second.isSelected)
        waitForSpeech(speech, playing: false)

        speech.tap()
        waitForSpeechToFinish(speech)
    }

    private func waitForSpeechToFinish(_ speech: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        waitForSpeech(speech, playing: true, file: file, line: line)
        waitForSpeech(speech, playing: false, file: file, line: line)
    }

    private func waitForSpeech(_ speech: XCUIElement, playing: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let expected = playing ? "正在播放" : ""
        if (speech.value as? String ?? "") == expected { return }
        let state = NSPredicate { _, _ in (speech.value as? String ?? "") == expected }
        let expectation = XCTNSPredicateExpectation(predicate: state, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 30), .completed, file: file, line: line)
    }

    func testOldRoundTrailQuizAndResultSelection() throws {
        try launchReadyRound()
        tap("wordnet.review")
        tap("wordnet.trail.node.1")
        XCTAssertTrue(button("wordnet.trail.node.1").isSelected)
        assertNoDirectionalButtons()
        tap("wordnet.trail.details")
        XCTAssertEqual(element("wordnet.detailWord").label, "cat")
        tap("wordnet.detailDone")
        XCTAssertTrue(button("wordnet.trail.node.1").isSelected)
        tap("wordnet.trail.startQuiz")
        XCTAssertTrue(element("wordnet.quiz.progress").label.contains("0 / 6"))
        tap("wordnet.quiz.question.1")
        XCTAssertTrue(button("wordnet.quiz.question.1").isSelected)
        tap("wordnet.quiz.choice.0")
        XCTAssertTrue(element("wordnet.quiz.progress").label.contains("1 / 6"))
        tap("wordnet.quiz.submit")

        XCTAssertTrue(button("wordnet.quiz.retry").exists)
        XCTAssertEqual(button("wordnet.quiz.chinese").value as? String, "隐藏")
        assertNoDirectionalButtons()
        tap("wordnet.quiz.question.0")
        XCTAssertEqual(button("wordnet.quiz.speech").label, "朗读第 1 句")
        let choice = button("wordnet.quiz.choice.1")
        tap("wordnet.quiz.choice.1")
        XCTAssertTrue(choice.isSelected)
        let word = choice.label
        XCTAssertEqual(button("wordnet.quiz.speech").label, "朗读 \(word)")
        tap("wordnet.quiz.details")
        let term = element("wordnet.detailWord")
        XCTAssertTrue(term.waitForExistence(timeout: 5))
        XCTAssertFalse(term.label.isEmpty)
        XCTAssertTrue(button("wordnet.detailDone").label.contains("返回结果"))
        tap("wordnet.detailDone")
        XCTAssertTrue(choice.isSelected)
        XCTAssertEqual(button("wordnet.quiz.chinese").value as? String, "隐藏")
        let mark = button("wordnet.quiz.mark")
        let previouslyMarked = mark.isSelected
        let footer = buttonFrames(["wordnet.quiz.mark", "wordnet.quiz.details", "wordnet.quiz.speech", "wordnet.quiz.chinese"])
        mark.tap()
        XCTAssertEqual(choice.value as? String == "已标记", !previouslyMarked)
        assertFramesUnchanged(footer)
        mark.tap()
        assertFramesUnchanged(footer)
        tap("wordnet.quiz.retry")
        XCTAssertTrue(element("wordnet.quiz.progress").label.contains("0 / 6"))
    }

    func testLandscapeTrailAndQuizByTouch() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        try launchReadyRound()
        tap("wordnet.review")
        assertNoDirectionalButtons()
        tap("wordnet.trail.node.1")
        tap("wordnet.trail.details")
        XCTAssertTrue(button("wordnet.detailDone").isHittable)
        tap("wordnet.detailDone")
        XCTAssertTrue(button("wordnet.trail.node.1").isSelected)
        tap("wordnet.trail.startQuiz")
        tap("wordnet.quiz.question.0")
        revealWordBank(until: button("wordnet.quiz.choice.0"))
        tap("wordnet.quiz.choice.0")
        tap("wordnet.quiz.submit")
        let choice = button("wordnet.quiz.choice.0")
        revealWordBank(until: choice)
        XCTAssertTrue(choice.isHittable)
        choice.tap()
        XCTAssertTrue(choice.isSelected)
        assertNoDirectionalButtons()
        XCTAssertTrue(button("wordnet.quiz.details").isHittable)
        tap("wordnet.quiz.details")
        tap("wordnet.detailDone")
        XCTAssertTrue(choice.isSelected)
    }

    func testToolbarDimensionsAndSearchModes() throws {
        try launch(words: [], nodes: [apple])
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            XCTAssertFalse(button("wordnet.fullscreen").exists)
            let neighbors = ["wordnet.details", "wordnet.chinese", "wordnet.mark", "wordnet.speech"]
            let frames = buttonFrames(neighbors)
            let mark = button("wordnet.mark")
            let initiallyMarked = mark.isSelected
            attachScreenshot("词网标记切换前")
            mark.tap()
            XCTAssertEqual(mark.isSelected, !initiallyMarked)
            assertFramesUnchanged(frames)
            attachScreenshot("词网标记切换后")
            mark.tap()
            assertFramesUnchanged(frames)

            app.typeKey(.upArrow, modifierFlags: [])
            XCTAssertEqual(button("wordnet.details").label, "前往")
            assertFramesUnchanged(frames)
            tap("wordnet.details")
            tap("wordnet.back")
            XCTAssertEqual(button("wordnet.details").label, "详情")
            tap("wordnet.details")
            let detailWidth = try XCTUnwrap(frames["wordnet.details"]).width
            XCTAssertEqual(button("wordnet.detailDone").frame.width, detailWidth, accuracy: 0.5)
            let detailFrames = buttonFrames(["wordnet.detailDone", "wordnet.chinese", "wordnet.mark", "wordnet.speech"])
            mark.tap()
            assertFramesUnchanged(detailFrames)
            mark.tap()
            tap("wordnet.detailDone")

            tap("wordnet.search")
            let toggle = button("wordnet.searchInputMode")
            XCTAssertTrue(toggle.waitForExistence(timeout: 6))
            if !button("wordnet.searchKey.a").exists { toggle.tap() }
            let searchFrames = buttonFrames(["wordnet.searchInputMode", "wordnet.searchClose"])
            let confirm = button("wordnet.searchConfirm").frame
            toggle.tap()
            XCTAssertEqual(button("wordnet.searchConfirm").label, "前往")
            assertFramesUnchanged(searchFrames)
            XCTAssertEqual(button("wordnet.searchConfirm").frame.width, confirm.width, accuracy: 0.5)
            attachScreenshot("搜索结果")
            tap("wordnet.searchClose")
        }
    }

    func testQuizHeaderAndCorrectionLayout() throws {
        // All 24 words start each of their source sentences, so every answer is capitalized.
        // A lowercase choice is always a distractor, regardless of how the quiz is shuffled.
        let words = [108, 156, 272, 331, 416, 514, 532, 622, 831, 957, 965, 1003,
                     1038, 2834, 4412, 5085, 5140, 5334, 5987, 6147, 6178, 6273, 6543, 6553]
        let nodes = [186, 288, 532, 661, 836, 1040, 1077, 1268, 1726, 1966, 1976, 2056,
                     2116, 5406, 8157, 9355, 9455, 9753, 10864, 11130, 11182, 11327, 11757, 11772]
        try launch(words: words, nodes: nodes)
        tap("wordnet.review")
        tap("wordnet.trail.startQuiz")
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            let title = element("wordnet.quiz.bankTitle")
            XCTAssertTrue(title.waitForExistence(timeout: 6))
            revealWordBank(until: title)
            let hint = element("wordnet.quiz.bankHint").frame
            let clear = button("wordnet.quiz.clear").frame
            let fill = button("wordnet.quiz.fill").frame
            XCTAssertGreaterThan(hint.minX, title.frame.maxX)
            XCTAssertTrue(title.frame.minY < hint.maxY && hint.minY < title.frame.maxY)
            XCTAssertEqual(clear.midY, fill.midY, accuracy: 1)
            XCTAssertLessThanOrEqual(clear.maxX, fill.minX)
            let sameRow = title.frame.minY < clear.maxY && clear.minY < title.frame.maxY
            let combinedWidth = hint.maxX - title.frame.minX + 36 + fill.maxX - clear.minX
            if combinedWidth <= fill.maxX - title.frame.minX + 0.5 {
                XCTAssertTrue(sameRow, "两组控件有空间时应保持在同一行")
            }
            if sameRow {
                XCTAssertLessThanOrEqual(hint.maxX, clear.minX)
            } else {
                XCTAssertGreaterThanOrEqual(clear.minY, max(title.frame.maxY, hint.maxY))
            }
            attachScreenshot("候选词工具栏")
        }
        XCUIDevice.shared.orientation = .portrait
        let choices = (0..<8).map { button("wordnet.quiz.choice.\($0)") }
        let wrongChoice = try XCTUnwrap(choices.first { $0.label.first?.isLowercase == true })
        wrongChoice.tap()
        tap("wordnet.quiz.submit")
        tap("wordnet.quiz.chinese")
        let first = button("wordnet.quiz.question.0")
        XCTAssertTrue((first.value as? String)?.hasPrefix("错误") == true)
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            let selected = element("wordnet.quiz.gloss.selected.0")
            let correct = element("wordnet.quiz.gloss.correct.0")
            XCTAssertTrue(selected.waitForExistence(timeout: 5))
            XCTAssertTrue(correct.exists)
            XCTAssertGreaterThan(selected.frame.width, 1)
            XCTAssertGreaterThan(correct.frame.width, 1)
            XCTAssertLessThanOrEqual(selected.frame.maxX, correct.frame.minX + 0.5)
            XCTAssertEqual(selected.frame.minY, correct.frame.minY, accuracy: 2)
            attachScreenshot("错选词与正确词释义")
        }
    }

    private func revealWordBank(until target: XCUIElement) {
        // Short landscape windows use one scroll view for the questions and the word bank.
        for _ in 0..<6 {
            if target.exists && target.isHittable { return }
            app.scrollViews.firstMatch.swipeUp()
        }
    }

    private func buttonFrames(_ ids: [String]) -> [String: CGRect] {
        var frames: [String: CGRect] = [:]
        for id in ids {
            let control = button(id)
            XCTAssertTrue(control.waitForExistence(timeout: 5), id)
            XCTAssertGreaterThan(control.frame.width, 0, id)
            frames[id] = control.frame
        }
        return frames
    }

    private func assertFramesUnchanged(_ baseline: [String: CGRect], file: StaticString = #filePath, line: UInt = #line) {
        for (id, before) in baseline {
            let after = button(id).frame
            XCTAssertEqual(after.minX, before.minX, accuracy: 0.5, id, file: file, line: line)
            XCTAssertEqual(after.minY, before.minY, accuracy: 0.5, id, file: file, line: line)
            XCTAssertEqual(after.width, before.width, accuracy: 0.5, id, file: file, line: line)
            XCTAssertEqual(after.height, before.height, accuracy: 0.5, id, file: file, line: line)
        }
    }

    private func attachScreenshot(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name + (app.frame.width > app.frame.height ? " 横屏" : " 竖屏")
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func assertNoDirectionalButtons(file: StaticString = #filePath, line: UInt = #line) {
        let arrowButtons = app.buttons.matching(NSPredicate(format: "identifier MATCHES %@ OR label MATCHES %@",
                                                            #"wordnet\.direction\..*\.-?[01]\.-?[01]"#,
                                                            #"(左摇杆|右摇杆).*\s[←↑→↓↖↗↘↙]"#))
        XCTAssertEqual(arrowButtons.count, 0, file: file, line: line)
    }

    private func launchReadyRound() throws {
        // These 24 base word IDs and their noun nodes use the original offline dictionary ordering.
        let words = [1033, 140, 229, 94, 596, 941, 399, 408, 152, 105, 901, 318,
                     280, 771, 548, 332, 317, 252, 830, 718, 345, 284, 979, 701]
        let nodes = [2108, 254, 448, 149, 1205, 1933, 806, 823, 282, 178, 1852, 636,
                     546, 1586, 1107, 662, 635, 499, 1724, 1474, 695, 555, 2004, 1435]
        try launch(words: words, nodes: nodes)
    }

    private func launch(words: [Int], nodes: [Int]) throws {
        let round: [String: Any] = [
            "id": try XCTUnwrap(nodes.last),
            "start": try XCTUnwrap(nodes.first),
            "mode": "out", "words": words,
            "trail": nodes.map { ["id": $0, "breakBefore": false] as [String: Any] }
        ]
        let data = try JSONSerialization.data(withJSONObject: round)
        // The launch argument domain parses property-list syntax. Preserve the JSON as a string.
        let quotedJSON = try JSONEncoder().encode(String(decoding: data, as: UTF8.self))
        app.launchArguments = ["-wordnet-study-round", String(decoding: quotedJSON, as: UTF8.self),
                               "-wordnet-chinese", "false", "-wordnet-theme", "light"]
        app.launch()
        XCTAssertTrue(element("wordnet.current").waitForExistence(timeout: 25))
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func button(_ id: String) -> XCUIElement {
        app.buttons.matching(identifier: id).firstMatch
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = button(id)
        XCTAssertTrue(target.waitForExistence(timeout: 6), "找不到 \(id)", file: file, line: line)
        target.tap()
    }
}
