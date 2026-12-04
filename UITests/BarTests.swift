import XCTest

/// The bar of a phone: the swipe along it, what its buttons offer when held,
/// and the site's menu. Needs no sync chain, only the web.
final class BarTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad)
        app = XCUIApplication()
        app.launch()
    }

    /// Nothing copied is left behind: a simulator shares what is copied
    /// with the Mac it runs on, and so with every other simulator.
    override func tearDown() {
        UIPasteboard.general.items = []
    }

    /// A swipe along the bar shows the tab beside the one in front, and past
    /// the newest one a new tab, typing its address.
    func testASwipeAlongTheBarGoesThroughTheTabs() {
        open("https://example.org/", shows: "example.org")
        open("https://www.iana.org/", shows: "iana.org")

        // To the right: the tab opened before.
        swipeBar(by: 170)
        XCTAssertTrue(app.buttons["example.org"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["iana.org"].exists)
        // And back to the newer one.
        swipeBar(by: -170)
        XCTAssertTrue(app.buttons["iana.org"].waitForExistence(timeout: 5))
        // A short swipe changes nothing.
        swipeBar(by: -20)
        XCTAssertTrue(app.buttons["iana.org"].waitForExistence(timeout: 5))

        // Past the newest: the start page, with the keyboard for an address.
        let before = Int(app.buttons["Tabs"].value as? String ?? "") ?? 0
        swipeBar(by: -170)
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5))
        app.typeText("example.org\n")
        XCTAssertTrue(app.buttons["example.org"].waitForExistence(timeout: 30))
        XCTAssertEqual(app.buttons["Tabs"].value as? String, "\(before + 1)")
    }

    /// The button for the tabs, held, opens a new tab and closes the one in
    /// front.
    func testTheTabsButtonHeldOpensAndClosesTabs() {
        open("https://example.org/", shows: "example.org")
        let before = Int(app.buttons["Tabs"].value as? String ?? "") ?? 0

        app.buttons["Tabs"].press(forDuration: 1)
        XCTAssertTrue(app.collectionViews.buttons["New Private Tab"].waitForExistence(timeout: 5))
        // The row nearest the bar: it lies over the bar's own buttons.
        app.collectionViews.buttons["New Tab"].tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5))
        app.typeText("iana.org\n")
        XCTAssertTrue(app.buttons["iana.org"].waitForExistence(timeout: 30))
        XCTAssertEqual(app.buttons["Tabs"].value as? String, "\(before + 1)")

        app.buttons["Tabs"].press(forDuration: 1)
        app.collectionViews.buttons["Close Tab"].tap()
        // No tab in front: the start page, which lists the one left open.
        XCTAssertTrue(app.staticTexts["Open here"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Tabs"].exists)
    }

    /// The address, held, offers to copy it; the page's menu opens a new tab.
    func testTheAddressHeldAndThePagesMenu() {
        open("https://example.org/", shows: "example.org")

        app.buttons["address"].press(forDuration: 1)
        let copy = app.collectionViews.buttons["Copy Link"]
        XCTAssertTrue(copy.waitForExistence(timeout: 5))
        copy.tap()
        XCTAssertTrue(copy.waitForNonExistence(timeout: 5))
        // A tap still starts typing, the address in the field.
        app.buttons["address"].tap()
        XCTAssertEqual(app.textFields["Search or enter address"].value as? String, "https://example.org/")
        cancel()

        app.buttons["More"].tap()
        XCTAssertTrue(app.collectionViews.buttons["Share"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.collectionViews.buttons["Close Tab"].exists)
        app.collectionViews.buttons["New Tab"].tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5))
    }

    /// Back, held, lists the pages the tab came from, to go to one of them.
    func testBackHeldListsThePagesBefore() {
        open("https://www.iana.org/", shows: "iana.org")
        // The bar's own button, not one a page may have.
        let back = app.buttons.matching(identifier: "Back").allElementsBoundByIndex.first { $0.isHittable }!
        XCTAssertFalse(back.isEnabled)
        app.webViews.links.firstMatch.tap()
        XCTAssertTrue(back.wait(for: \.isEnabled, toEqual: true, timeout: 30))

        back.press(forDuration: 1)
        // The one page before, by its place: whether a row's second line
        // (the site) reaches tests differs between iOS versions.
        let before = app.collectionViews.buttons.firstMatch
        XCTAssertTrue(before.waitForExistence(timeout: 5))
        XCTAssertEqual(app.collectionViews.buttons.count, 1)
        before.tap()
        XCTAssertTrue(back.wait(for: \.isEnabled, toEqual: false, timeout: 30))
        // Now there is a page to go forward to, and a button for it.
        XCTAssertTrue(app.buttons["Forward"].firstMatch.waitForExistence(timeout: 5))
    }

    /// The site's menu, at the start of the address, changes the text size
    /// step by step and stays open meanwhile.
    func testTheSitesMenuChangesTheTextSize() {
        open("https://example.org/", shows: "example.org")

        app.buttons["Site Settings"].tap()
        XCTAssertTrue(app.collectionViews.buttons["Find on Page"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.collectionViews.buttons["Desktop Site"].exists)
        app.collectionViews.buttons["Text Size: 100 %"].tap()
        let larger = app.collectionViews.buttons["Larger"]
        XCTAssertTrue(larger.waitForExistence(timeout: 5))
        larger.tap()
        larger.tap()
        XCTAssertTrue(app.collectionViews.buttons["Text Size: 120 %"].waitForExistence(timeout: 5))
        app.collectionViews.buttons["Smaller"].tap()
        XCTAssertTrue(app.collectionViews.buttons["Text Size: 110 %"].waitForExistence(timeout: 5))
        // Back to the site's own size, which ends the menu.
        app.collectionViews.buttons["Actual Size"].tap()
        XCTAssertTrue(larger.waitForNonExistence(timeout: 5))
        app.buttons["Site Settings"].tap()
        XCTAssertTrue(app.collectionViews.buttons["Text Size: 100 %"].waitForExistence(timeout: 5))
    }

    /// A new tab offers a copied web link, also one inside other text, and
    /// nothing for text without one.
    func testACopiedLinkIsOfferedForANewTab() {
        open("https://example.org/", shows: "example.org")
        let offer = app.staticTexts["Copied Link"]

        UIPasteboard.general.string = "nothing to open here"
        app.buttons["More"].tap()
        app.collectionViews.buttons["New Tab"].tap()
        XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5))
        XCTAssertFalse(offer.waitForExistence(timeout: 2))
        cancel()

        UIPasteboard.general.string = "read https://www.iana.org/ first"
        app.textFields["Search or enter address"].tap()
        XCTAssertTrue(offer.waitForExistence(timeout: 5))
        // Typing takes the offer away: the rows are for what is typed.
        app.typeText("e")
        XCTAssertTrue(offer.waitForNonExistence(timeout: 5))
    }

    /// A tab is opened once more beside itself and moved to another space,
    /// from the page's menu; its row, held, offers both.
    func testATabIsDuplicatedAndMovedToAnotherSpace() {
        open("https://example.org/", shows: "example.org")
        let before = Int(app.buttons["Tabs"].value as? String ?? "") ?? 0

        app.buttons["More"].tap()
        app.collectionViews.buttons["Duplicate Tab"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == 'Tabs' AND value == %@", "\(before + 1)"))
            .firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["example.org"].waitForExistence(timeout: 30))

        // To the private space, which has no other tab: the tab stays on
        // screen, and the space in front is its new one.
        app.buttons["More"].tap()
        app.collectionViews.buttons["Move to"].tap()
        app.collectionViews.buttons["Private"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == 'Tabs' AND value == '1'"))
            .firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Private, example.org"].waitForExistence(timeout: 30))

        // Its row in the sheet, held.
        app.buttons["Tabs"].tap()
        let row = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Example Domain'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.press(forDuration: 1.2)
        // The sidebar's own menu, beside the row: a line per space to move to.
        XCTAssertTrue(app.buttons["Move to “Home”"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Duplicate Tab"].exists)
        XCTAssertTrue(app.buttons["Copy Link"].exists)
        // The one of the menu: a hardware keyboard's key of that name is hidden.
        app.buttons.matching(identifier: "Close Tab").allElementsBoundByIndex.first { $0.isHittable }?.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'No tabs open'")).firstMatch
            .waitForExistence(timeout: 5))
    }

    /// Hand `address` to the app as another app would, and wait for its
    /// page: the bar then shows `site`.
    private func open(_ address: String, shows site: String) {
        app.open(URL(string: address)!)
        XCTAssertTrue(app.buttons[site].waitForExistence(timeout: 30))
    }

    /// End typing in the address field, with the bar's own button.
    private func cancel() {
        app.buttons.matching(identifier: "Cancel").allElementsBoundByIndex.first { $0.isHittable }?.tap()
    }

    /// Drag the address `by` points to the right (to the left: negative).
    private func swipeBar(by distance: CGFloat) {
        let start = app.buttons["address"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: distance, dy: 0)))
    }
}
