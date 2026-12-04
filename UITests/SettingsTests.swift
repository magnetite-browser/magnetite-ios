import XCTest

/// The settings: their sections and the search, a space's own page, the
/// list of spaces, and links without their trackers. Needs the demo sync
/// server of magnetite-mobile-core (`cargo run --example demo_server`) and a
/// fresh install of the app. It changes the demo chain; start the server
/// again before the other tests.
final class SettingsTests: XCTestCase {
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

    func testASpaceIsChangedSortedAddedAndDeletedInTheSettings() {
        // The space in front has a row of its own on top.
        open()
        app.staticTexts["Name, icon and color of this space"].tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "House\n")
        app.buttons["Plane"].tap()
        app.buttons["Red"].tap()
        XCTAssertTrue(app.buttons["Red"].isSelected && app.buttons["Plane"].isSelected)
        close()
        XCTAssertTrue(app.staticTexts["House"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.images["Waiting to sync"].waitForNonExistence(timeout: 10), "written into the chain")

        // The list of spaces takes a new one, and the search finds it.
        open()
        app.staticTexts["Spaces"].firstMatch.tap()
        // Asked for in a sheet: its name, and the icon and color it starts with.
        app.navigationBars.buttons["New Space"].tap()
        let new = app.textFields["Name"]
        XCTAssertTrue(new.waitForExistence(timeout: 5))
        new.typeText("Trip")
        app.buttons["Compass"].tap()
        app.buttons["Teal"].tap()
        app.buttons["Add"].tap()
        XCTAssertTrue(app.staticTexts["Trip"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("trip")
        app.staticTexts["Trip"].firstMatch.tap()

        // Deleted from its own page, after a question.
        app.swipeUp()
        app.buttons["Delete Space…"].tap()
        app.buttons["Delete Space"].tap()
        close()
        open()
        app.staticTexts["Spaces"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["House"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Trip"].exists)
    }

    func testLinksLoseTheirTrackersWhenOpenedAndWhenCopied() {
        // The search leads to the switches, which are on.
        open()
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("tracker")
        app.staticTexts["Remove Trackers From Links"].firstMatch.tap()
        let copied = app.switches["Copied and Shared Links"]
        XCTAssertTrue(copied.waitForExistence(timeout: 5))
        XCTAssertEqual(copied.value as? String, "1")
        XCTAssertEqual(app.switches["Links From Other Apps"].value as? String, "1")
        close()

        // A link from another app comes in without them: the demo server
        // has no page for the address with them.
        let (clean, tracked) = ("\(server)/demo/ads", "\(server)/demo/ads?utm_source=mail&fbclid=abc")
        app.open(URL(string: tracked)!)
        XCTAssertTrue(app.webViews.staticTexts["Content blocking"].waitForExistence(timeout: 30))
        let field = app.textFields["Search or enter address"]
        app.buttons["address"].tap()
        XCTAssertEqual(field.value as? String, clean)

        // An address that is typed stays as it was typed; copied, it loses
        // them, and "Paste and Go" then finds the page.
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: clean.count) + tracked + "\n")
        XCTAssertTrue(app.webViews.staticTexts["Content blocking"].waitForNonExistence(timeout: 10))
        app.buttons["address"].press(forDuration: 1)
        app.collectionViews.buttons["Copy Link"].tap()
        app.buttons["address"].press(forDuration: 1)
        app.collectionViews.buttons["Paste and Go"].tap()
        XCTAssertTrue(app.webViews.staticTexts["Content blocking"].waitForExistence(timeout: 30))
        app.buttons["address"].tap()
        XCTAssertEqual(field.value as? String, clean)
    }

    func testFavoritesAndBookmarksAreAddedRenamedAndRemoved() {
        // A favorite by its address, named after its site.
        open()
        app.staticTexts["Favorites"].firstMatch.tap()
        app.navigationBars.buttons["New Favorite"].tap()
        // The sheet's address field, by what it shows while empty.
        let address = app.textFields["example.com"]
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Add"].isEnabled, "no address yet")
        address.typeText("docs.rs")
        app.buttons["Add"].tap()
        let added = app.staticTexts["docs.rs"].firstMatch
        XCTAssertTrue(added.waitForExistence(timeout: 5))
        // Swiped: renamed, then removed.
        row("docs.rs").swipeLeft()
        app.buttons["Rename"].tap()
        let name = app.alerts.textFields.firstMatch
        name.tap()
        name.clearAndType("Docs")
        // The keyboard moves the alert: wait for it, or the tap misses.
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 5)
        app.alerts.buttons["Rename"].tap()
        let renamed = app.staticTexts["Docs"].firstMatch
        XCTAssertTrue(renamed.waitForExistence(timeout: 5))
        row("Docs").swipeLeft()
        app.buttons["Remove"].tap()
        XCTAssertTrue(renamed.waitForNonExistence(timeout: 5))

        // A bookmark, into the space picked in its sheet.
        app.navigationBars.buttons.firstMatch.tap()
        app.staticTexts["Bookmarks"].firstMatch.tap()
        app.navigationBars.buttons["New Bookmark"].tap()
        let page = app.textFields["example.com"]
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        page.typeText("lib.rs")
        app.buttons["Work"].firstMatch.tap()
        app.buttons["Add"].tap()
        let saved = app.staticTexts["lib.rs"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertTrue(app.images["Waiting to sync"].waitForNonExistence(timeout: 10), "written into the chain")
        row("lib.rs").swipeLeft()
        app.buttons["Remove"].tap()
        XCTAssertTrue(saved.waitForNonExistence(timeout: 5))
    }

    /// The whole line of a list, which is what a swipe has to cross.
    private func row(_ text: String) -> XCUIElement {
        app.cells.containing(.staticText, identifier: text).firstMatch
    }

    private func open() {
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    /// "Done" is on the settings' first page: back to it from any other.
    private func close() {
        let done = app.buttons["settings.done"]
        while !done.exists { app.navigationBars.buttons.firstMatch.tap() }
        done.tap()
    }
}
