import XCTest

/// Changing the chain's sidebar and archive from the phone: the change shows
/// at once, marked as waiting, and the mark goes once the phone wrote it.
/// The demo server of magnetite-mobile-core plays a desktop (`/demo/apply`
/// makes what is left for one); run it on another port with
/// `TEST_RUNNER_DEMO_SERVER=http://localhost:…`.
final class EditingTests: XCTestCase {
    /// The demo chain's sync code (32 zero bytes).
    private let words = Array(repeating: "abandon", count: 23).joined(separator: " ") + " art"
    private let server = ProcessInfo.processInfo.environment["DEMO_SERVER"] ?? "http://localhost:8787"
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad)
        app = XCUIApplication()
        app.launch()
        app.buttons["Join a Sync Chain"].firstMatch.tap()
        app.buttons["Your own server"].tap()
        let address = app.textFields["https://sync.example.org"]
        address.tap()
        address.typeText(server)
        let code = app.textFields["24 words"]
        code.tap()
        code.typeText(words)
        app.buttons["Join"].tap()
        XCTAssertTrue(app.staticTexts["Wikipedia"].waitForExistence(timeout: 15))
    }

    func testAPinAndARenameAreWrittenIntoTheChain() {
        // Pin the page of a favorite from the page's menu.
        app.staticTexts["Example"].firstMatch.tap()
        XCTAssertTrue(app.webViews.staticTexts["Learn more"].waitForExistence(timeout: 30))
        app.buttons["More"].tap()
        app.collectionViews.buttons["Pin in “Home”"].tap()
        app.buttons["Tabs"].tap()
        // The pinned page shows at once; the mark that it waits goes as
        // soon as the phone wrote it into the chain.
        let waiting = app.images["Waiting to sync"]
        XCTAssertTrue(waiting.waitForNonExistence(timeout: 10))

        // Rename a favorite by holding it.
        app.staticTexts["Wikipedia"].firstMatch.press(forDuration: 1.2)
        app.buttons["Rename…"].tap()
        let name = app.alerts.textFields.firstMatch
        name.tap()
        name.clearAndType("Wiki")
        // The keyboard moves the alert: wait for it, or the tap misses.
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 5)
        app.alerts.buttons["Rename"].tap()
        XCTAssertTrue(app.staticTexts["Wiki"].waitForExistence(timeout: 5))
        XCTAssertTrue(waiting.waitForNonExistence(timeout: 10))

        // The phone wrote both itself: no desktop is asked to make them,
        // and they are still there after a sync.
        syncNow()
        XCTAssertEqual(demo("apply").trimmingCharacters(in: .whitespacesAndNewlines), "0", "nothing left for a desktop")
        syncNow()
        XCTAssertFalse(waiting.exists)
        XCTAssertTrue(app.staticTexts["Wiki"].exists)
        XCTAssertTrue(app.staticTexts["Example Domain"].exists)

        // A favorite removed here goes to the chain's archive, and a tap
        // there brings it back as a tab and takes it out of the archive.
        app.staticTexts["Wiki"].firstMatch.press(forDuration: 1.2)
        app.buttons["Remove from Favorites"].tap()
        XCTAssertTrue(app.staticTexts["Wiki"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(waiting.waitForNonExistence(timeout: 10))
        openArchive()
        let archived = app.staticTexts["Wiki"]
        XCTAssertTrue(archived.waitForExistence(timeout: 5))
        archived.tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 30))
        app.buttons["Tabs"].tap()
        XCTAssertTrue(waiting.waitForNonExistence(timeout: 10))
        openArchive()
        XCTAssertTrue(app.staticTexts["No Archived Tabs"].waitForExistence(timeout: 5), "still in the archive")

        // A tab closed here goes to the archive too, for the other devices
        // to bring back.
        app.navigationBars["Archive"].buttons["Done"].tap()
        app.open(URL(string: "\(server)/demo/ads")!)
        XCTAssertTrue(app.webViews.staticTexts["Content blocking"].waitForExistence(timeout: 30))
        app.buttons["Tabs"].tap()
        // The newest tab is the first of those open here.
        app.buttons["Close"].firstMatch.tap()
        openArchive()
        XCTAssertTrue(app.staticTexts["Content blocking"].waitForExistence(timeout: 5))
    }

    private func openArchive() {
        app.buttons["Library"].firstMatch.tap()
        app.buttons["Archive"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Archive"].waitForExistence(timeout: 5))
    }

    private func syncNow() {
        app.buttons["Settings"].firstMatch.tap()
        // "Sync" is further down the list than the screen shows.
        let sync = app.staticTexts["Sync"].firstMatch
        if !sync.waitForExistence(timeout: 2) { app.collectionViews.firstMatch.swipeUp() }
        sync.tap()
        let now = app.buttons["Sync Now"]
        XCTAssertTrue(now.waitForExistence(timeout: 5))
        now.tap()
        sleep(2)
        // "Done" is on the settings' first page: back to it.
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["settings.done"].tap()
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

extension XCUIElement {
    func clearAndType(_ text: String) {
        let current = value as? String ?? ""
        typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + text)
    }
}
