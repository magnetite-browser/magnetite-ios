import XCTest

/// A space's page on a phone: the favorites in their row, what is pinned as
/// tiles, a folder's sheet, the tabs open here as cards, and the list of
/// spaces behind the space's name. Needs the demo sync server of
/// magnetite-mobile-core; joins its chain unless the app already did. It
/// changes nothing in the chain.
final class SpacePageTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad)
        app = XCUIApplication()
        app.launch()
        app.backToStart()
        app.joinDemoChain()
        app.closeAllTabs()
    }

    /// A tab open here is a card with a picture of its page, its name below
    /// and a button to close it. Over a page the sidebar comes up at the
    /// cards, with the way back up to what is pinned; a tab that shows a
    /// pinned page marks the page's tile.
    func testOpenTabsAreCardsAndTheSidebarComesUpAtThem() {
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'No tabs open'")).firstMatch.exists)
        XCTAssertFalse(app.pinned("Magnetite").isSelected)
        app.pinned("Magnetite").tap()
        XCTAssertTrue(app.buttons["magnetitebrowser.org"].waitForExistence(timeout: 30))
        app.buttons["Tabs"].tap()

        // At the cards: their heading says how many, and the way up is there.
        let card = app.card("Magnetite")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.isHittable)
        XCTAssertTrue(card.isSelected, "the tab on screen")
        XCTAssertTrue(app.staticTexts["1"].exists)
        XCTAssertTrue(app.images["Pinned"].exists, "it shows a pinned page")
        // The favorites stay in view, above the list.
        XCTAssertTrue(app.buttons["Wikipedia"].firstMatch.isHittable)
        app.showPinned()
        XCTAssertTrue(app.pinned("Magnetite").isHittable)
        XCTAssertTrue(app.pinned("Magnetite").isSelected, "open here")

        // A tap on the card shows its tab again.
        card.tap()
        XCTAssertTrue(app.buttons["magnetitebrowser.org"].waitForExistence(timeout: 5))
        app.buttons["Tabs"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        app.close(card)
        XCTAssertTrue(card.waitForNonExistence(timeout: 5))
        // The pinned page stays, no longer marked.
        XCTAssertTrue(app.pinned("Magnetite").waitForExistence(timeout: 5))
        XCTAssertFalse(app.pinned("Magnetite").isSelected)
    }

    /// "+" in the sidebar over a page starts the new tab in the space the
    /// sidebar shows, not in the first one (the keyboard once squeezed the
    /// sheet as it went, and its pages turned back to the first space). In
    /// the private space, whose closed tab leaves nothing in the chain.
    func testANewTabFromTheSidebarStaysInItsSpace() {
        app.space("Private").tap()
        XCTAssertTrue(app.staticTexts["Private tabs"].waitForExistence(timeout: 5))
        app.textFields["Search or enter address"].tap()
        app.typeText("example.org\n")
        XCTAssertTrue(app.buttons["Private, example.org"].waitForExistence(timeout: 30))
        for _ in 0..<3 {
            app.buttons["Tabs"].tap()
            XCTAssertTrue(app.card("Example Domain").waitForExistence(timeout: 5))
            app.touchable("New Tab").tap()
            XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 8))
            let cancel = app.buttons.matching(identifier: "Cancel").allElementsBoundByIndex.first { $0.isHittable }
            XCTAssertNotNil(cancel)
            sleep(1)
            XCTAssertTrue(app.space("Private").isSelected)
            XCTAssertFalse(app.space("Home").isSelected)
            cancel?.tap()
            app.card("Example Domain").tap()
            XCTAssertTrue(app.buttons["Tabs"].waitForExistence(timeout: 8))
        }
        // As it was found: no tab, the first space.
        app.backToStart()
        app.space("Home").tap()
    }

    /// A page in a folder's sheet opens from the start page, and the sheet
    /// goes with the start page.
    func testAPageInAFolderOpensAndItsSheetGoes() {
        app.pinned("Reading").tap()
        XCTAssertTrue(app.inFolder("Rust").waitForExistence(timeout: 5))
        app.inFolder("Rust").tap()
        XCTAssertTrue(app.buttons["address"].waitForExistence(timeout: 30))
        XCTAssertTrue(app.inFolder("Rust").waitForNonExistence(timeout: 5), "the folder's sheet is gone")
    }

    /// The tabs of the other devices are a row that says how many, and
    /// lists them at a tap.
    func testTheOtherDevicesTabsAreListedAtATap() {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'On Your Other Devices'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["github.com"].exists)
        row.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '.'")).firstMatch.waitForExistence(timeout: 5))
        row.tap()
    }

    /// The space's name lists the spaces by name, each with what it holds;
    /// a tap shows the space.
    func testTheSpacesNameListsTheSpaces() {
        XCTAssertEqual(app.spaceTitle.label, "Home")
        app.spaceTitle.tap()
        XCTAssertTrue(app.staticTexts["Spaces"].waitForExistence(timeout: 5))
        let work = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Work' AND identifier != 'space.switch'")).firstMatch
        XCTAssertTrue(work.exists)
        XCTAssertTrue(work.label.contains("No open tabs"))
        XCTAssertTrue(app.buttons["New Space"].exists)
        work.tap()
        XCTAssertTrue(app.staticTexts["Spaces"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.pinned("magnetite").waitForExistence(timeout: 5))
        XCTAssertEqual(app.spaceTitle.label, "Work")
        app.space("Home").tap()
        XCTAssertTrue(app.pinned("Magnetite").waitForExistence(timeout: 5))
    }
}
