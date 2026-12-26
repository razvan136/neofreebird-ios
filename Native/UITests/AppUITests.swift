import XCTest

@MainActor
final class AppUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SampleAccount", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    func testTwitterEntry() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-SampleAccount", "-ShowWelcome", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
        ]
        app.launch()
        let signIn = app.buttons["twitter-sign-in"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 12))
        XCTAssertFalse(app.textFields["OAuth 2.0 Client ID"].exists)
        signIn.tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 8))
        let shortcuts = app.buttons["Twitter Shortcuts"].firstMatch
        XCTAssertTrue(shortcuts.waitForExistence(timeout: 5))
        // Exercise real touch delivery if X serves its form. Offline runs still
        // cover the native controls and the isolated sign-out path.
        let field = app.webViews.firstMatch.textFields.firstMatch
        if field.waitForExistence(timeout: 12) {
            field.tap()
            XCTAssertEqual(app.state, .runningForeground)
        }
        shortcuts.tap()
        let bookmarks = app.buttons["Bookmarks"].firstMatch
        XCTAssertTrue(bookmarks.waitForExistence(timeout: 5))
        for name in ["Messages", "Mentions", "Compose", "Search", "Home"] {
            XCTAssertTrue(app.buttons[name].firstMatch.exists)
        }
        bookmarks.tap()
        XCTAssertTrue(bookmarks.waitForNonExistence(timeout: 5))
        let menu = app.buttons["Twitter Options"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        app.buttons["Sign Out on This Device"].firstMatch.tap()
        app.buttons["Sign Out"].firstMatch.tap()
        XCTAssertTrue(signIn.waitForExistence(timeout: 8))
        app.buttons["Try Sample Account"].tap()
        XCTAssertTrue(app.buttons["Settings"].firstMatch.waitForExistence(timeout: 8))
    }

    func testProfile() {
        let app = launch()
        let profile = app.buttons["My Profile"].firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout: 12))
        profile.tap()
        XCTAssertTrue(app.staticTexts["Weekends on the trail. Film in the fridge."].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["Compose"].firstMatch.isHittable)
    }

    func testTimelineAndActions() {
        let app = launch()
        let like = app.buttons["Like"].firstMatch
        XCTAssertTrue(like.waitForExistence(timeout: 12))
        like.tap()
        XCTAssertTrue(app.buttons["Unlike"].firstMatch.waitForExistence(timeout: 3))
        app.buttons["Bookmark"].firstMatch.tap()
        app.tabBars.buttons["Bookmarks"].tap()
        XCTAssertTrue(
            app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'The fog rolled'")).firstMatch
                .waitForExistence(timeout: 5))
        app.tabBars.buttons["Messages"].tap()
        XCTAssertTrue(app.staticTexts["Mia Rivera"].firstMatch.waitForExistence(timeout: 5))
    }

    func testSettingsAndComposition() {
        let app = launch()
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 12))
        settings.tap()
        XCTAssertTrue(app.staticTexts["Appearance"].waitForExistence(timeout: 5))
        app.buttons["Done"].firstMatch.tap()
        app.buttons["Compose"].firstMatch.tap()
        let text = app.textFields.firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        text.tap()
        text.typeText("Good morning")
        let photos = app.buttons["Add Photos"].firstMatch
        XCTAssertTrue(photos.isHittable)
        if app.keyboards.firstMatch.exists {
            XCTAssertLessThanOrEqual(photos.frame.maxY, app.keyboards.firstMatch.frame.minY)
        }
        app.buttons["Tweet"].firstMatch.tap()
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertEqual(text.value as? String, "Good morning")
    }

    func testSearchAndViewer() {
        let app = launch()
        let image = app.buttons["The Golden Gate Bridge rising above the morning fog."].firstMatch
        XCTAssertTrue(image.waitForExistence(timeout: 12))
        image.tap()
        let close = app.buttons["Close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        close.tap()
        app.tabBars.buttons["Search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        field.tap()
        field.typeText("postcard\n")
        XCTAssertTrue(
            app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'your city'")).firstMatch
                .waitForExistence(timeout: 5))
    }

    func testOpenThread() {
        let app = launch()
        let post = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'The fog rolled'")).firstMatch
        XCTAssertTrue(post.waitForExistence(timeout: 12))
        post.tap()
        XCTAssertTrue(app.staticTexts["That light on the cables!"].waitForExistence(timeout: 6))
    }
}
