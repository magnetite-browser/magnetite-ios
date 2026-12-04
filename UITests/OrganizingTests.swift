import XCTest

/// Sorting and tidying from the phone: a row of the sidebar held and moved,
/// its menu, the folders of the pinned tabs, and the settings' pages for
/// tabs, pinned tabs and website data. Needs the demo sync server of
/// magnetite-mobile-core and a fresh install of the app. It changes the
/// demo chain; start the server again before the other tests.
final class OrganizingTests: XCTestCase {
    /// The demo chain's sync code (32 zero bytes).
    private let words = Array(repeating: "abandon", count: 23).joined(separator: " ") + " art"
    private let server = ProcessInfo.processInfo.environment["DEMO_SERVER"] ?? "http://localhost:8787"
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad)
        app = XCUIApplication()
        app.launch()
        // Joined by the test before this one, in the same run.
        if app.buttons["Join a Sync Chain"].firstMatch.waitForExistence(timeout: 3) {
            app.buttons["Join a Sync Chain"].firstMatch.tap()
            app.buttons["Your own server"].tap()
            let address = app.textFields["https://sync.example.org"]
            address.tap()
            address.typeText(server)
            let code = app.textFields["24 words"]
            code.tap()
            code.typeText(words)
            app.buttons["Join"].tap()
        }
        XCTAssertTrue(app.staticTexts["Wikipedia"].waitForExistence(timeout: 15))
    }

    func testARowHeldAndMovedIsSortedAndHeldStillShowsItsMenu() {
        let waiting = app.images["Waiting to sync"]
        // A favorite, moved, takes the place of the one it is let go over.
        XCTAssertLessThan(middle("Wikipedia").x, middle("Hacker News").x)
        carry("Wikipedia", to: "Hacker News")
        XCTAssertGreaterThan(middle("Wikipedia").x, middle("Hacker News").x)

        // A pinned page let go over a folder goes into it: below it, and
        // further in than before.
        let before = middle("Magnetite")
        XCTAssertLessThan(before.y, middle("Reading").y)
        carry("Magnetite", to: "Later")
        XCTAssertGreaterThan(middle("Magnetite").y, middle("Later").y)
        XCTAssertGreaterThan(middle("Magnetite").x, before.x)
        XCTAssertTrue(waiting.waitForNonExistence(timeout: 10), "written into the chain")

        // Held and not moved: its menu, which moves it out again.
        app.staticTexts["Magnetite"].firstMatch.press(forDuration: 1.2)
        app.buttons["Move to Top Level"].tap()
        XCTAssertTrue(app.buttons["Move to Top Level"].waitForNonExistence(timeout: 3))
        sleep(1)
        XCTAssertEqual(middle("Magnetite").x, before.x, accuracy: 2)

        // A folder that is deleted leaves what it held pinned.
        app.staticTexts["Later"].firstMatch.press(forDuration: 1.2)
        app.buttons["Delete Folder"].tap()
        XCTAssertTrue(app.staticTexts["Later"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["MDN Web Docs"].exists)
        XCTAssertTrue(waiting.waitForNonExistence(timeout: 10))
        // The phone wrote all of it itself.
        XCTAssertEqual(demo("apply"), "0", "nothing left for a desktop")
    }

    func testTheSettingsSortPinnedTabsAndTidyTabsAndWebsiteData() {
        // A pinned page that went elsewhere offers the way back.
        app.staticTexts["Rust"].firstMatch.tap()
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 15))
        app.buttons["address"].tap()
        app.textFields["Search or enter address"].typeText("\(server)/demo/ads\n")
        XCTAssertTrue(app.webViews.staticTexts["Content blocking"].waitForExistence(timeout: 30))
        app.buttons["More"].tap()
        app.collectionViews.buttons["Back to “Rust”"].tap()
        XCTAssertTrue(app.webViews.staticTexts["Content blocking"].waitForNonExistence(timeout: 30))
        app.buttons["Tabs"].tap()

        // The space's pinned tabs in the settings: a new folder.
        app.buttons["Settings"].firstMatch.tap()
        app.staticTexts["Name, icon and color of this space"].firstMatch.tap()
        app.staticTexts["Pinned Tabs"].firstMatch.tap()
        app.navigationBars.buttons["New Folder"].tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.typeText("Tools")
        app.buttons["Add"].tap()
        XCTAssertTrue(app.staticTexts["Tools"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()

        // When tabs are archived, as the desktop offers it.
        app.staticTexts["Tabs"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Archive Tabs After"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()

        // The sites that keep something here.
        app.collectionViews.firstMatch.swipeUp()
        app.staticTexts["Data and Privacy"].firstMatch.tap()
        app.staticTexts["Website Data"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Website Data"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.searchFields["Search Sites"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["settings.done"].tap()
        // The folder made in the settings is in the sidebar.
        XCTAssertTrue(app.staticTexts["Tools"].waitForExistence(timeout: 5))
    }

    /// The middle of the first text `text` on screen.
    private func middle(_ text: String) -> CGPoint {
        let frame = app.staticTexts[text].firstMatch.frame
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    /// Hold the row of `text`, move it over the row of `target`, let go.
    private func carry(_ text: String, to target: String) {
        let from = app.staticTexts[text].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let to = app.staticTexts[target].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 1.0, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.5)
        sleep(1)
    }

    /// Ask the demo server to play a desktop: `apply` makes the phones' changes.
    private func demo(_ action: String) -> String {
        var request = URLRequest(url: URL(string: "\(server)/demo/\(action)")!)
        request.httpMethod = "POST"
        let done = expectation(description: action)
        var answer = ""
        URLSession.shared.dataTask(with: request) { data, _, _ in
            answer = String(decoding: data ?? Data(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 10)
        return answer
    }
}
