import XCTest

final class MyAtlasUITests: XCTestCase {
    func testAtlasHomeLoadsAndOpensTabsAndCaptureSheet() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.staticTexts["myatlas"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Offline atlas"].exists)
        XCTAssertTrue(app.buttons["save-place-button"].exists)

        app.buttons["save-place-button"].tap()
        XCTAssertTrue(app.navigationBars["Save place"].waitForExistence(timeout: 3))
        app.buttons["Cancel"].tap()

        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 3))

        app.tabBars.buttons["Offline"].tap()
        XCTAssertTrue(app.navigationBars["Offline"].waitForExistence(timeout: 3))
    }

    func testInteractiveDemoWalkthrough() {
        let app = XCUIApplication()
        // Start from a known permission state so recording a walk always shows the system prompt.
        app.resetAuthorizationStatus(for: .location)
        app.launch()

        XCTAssertTrue(app.staticTexts["myatlas"].waitForExistence(timeout: 6))
        pause(1.0)

        // 1. Open Map style menu -> switch to Satellite -> switch back to Auto
        let mapStyleButton = app.buttons["Map style"]
        if mapStyleButton.waitForExistence(timeout: 2) {
            mapStyleButton.tap()
            let satelliteItem = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Satellite")).firstMatch
            if satelliteItem.waitForExistence(timeout: 2) {
                satelliteItem.tap()
                pause(0.9)
                if mapStyleButton.waitForExistence(timeout: 2) {
                    mapStyleButton.tap()
                    let autoItem = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Auto")).firstMatch
                    if autoItem.waitForExistence(timeout: 2) {
                        autoItem.tap()
                        pause(0.6)
                    }
                }
            }
            XCTAssertTrue(mapStyleButton.waitForExistence(timeout: 2))
            XCTAssertTrue(mapStyleButton.isHittable)
        }

        // 2. Category filter -> back to All, then Explore drawer expand & collapse
        let viewpointChip = app.buttons["Viewpoint"]
        if viewpointChip.exists {
            viewpointChip.tap()
            pause(0.6)
            viewpointChip.tap()
            pause(0.5)
        }
        let exploreButton = app.buttons["Show places and regions"]
        if exploreButton.waitForExistence(timeout: 2) {
            exploreButton.tap()
            pause(0.9)
            let hideButton = app.buttons["Hide places and regions"]
            if hideButton.waitForExistence(timeout: 2) {
                hideButton.tap()
                pause(0.5)
            }
        }

        // 3. Record Walk HUD -> Pause -> Finish sheet preview -> Resume -> Discard
        let walkButton = app.buttons["Record walk"]
        if walkButton.waitForExistence(timeout: 2) {
            walkButton.tap()
            allowLocationIfPrompted()
            XCTAssertTrue(app.staticTexts["Recording walk"].waitForExistence(timeout: 3))
            pause(0.9)

            if app.buttons["Pause"].exists {
                app.buttons["Pause"].tap()
                pause(0.6)
            }
            if app.buttons["Finish"].exists {
                app.buttons["Finish"].tap()
                let saveWalkBar = app.navigationBars["Save walk"]
                if saveWalkBar.waitForExistence(timeout: 2) {
                    pause(0.7)
                    // The paused walk panel also has a "Resume" button, so tap the sheet's own.
                    let resumeInSheet = saveWalkBar.buttons["Resume"]
                    if resumeInSheet.exists {
                        resumeInSheet.tap()
                        pause(0.5)
                    }
                }
            }
            if app.buttons["Discard walk"].exists {
                app.buttons["Discard walk"].tap()
                pause(0.4)
                let confirmButton = app.buttons.matching(identifier: "Discard walk").allElementsBoundByIndex.last
                if let confirmButton, confirmButton.exists {
                    confirmButton.tap()
                    pause(0.5)
                }
            }
        }

        // 4. Interactive Save Place flow (scroll to Details, type Place Name + City + Note, toggle Favorite, Save)
        app.buttons["save-place-button"].tap()
        XCTAssertTrue(app.navigationBars["Save place"].waitForExistence(timeout: 4))
        pause(0.7)

        let nameField = app.textFields["Place name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 3))
        nameField.tap()
        nameField.typeText("Alfama Overlook")

        let cityField = app.textFields["City or region"]
        if cityField.exists {
            cityField.tap()
            cityField.typeText("Lisbon, Portugal")
        }

        let favSwitch = app.switches["Favorite"]
        if favSwitch.exists {
            favSwitch.tap()
        }

        // The note field is a vertical-axis TextField. Scroll until it sits below the navigation
        // bar, because a tap under the bar lands on the bar and never focuses the field.
        let noteField = app.textFields["What do you want to remember about this place?"]
        let navigationBar = app.navigationBars["Save place"]
        for _ in 0..<4 where !(noteField.isHittable && noteField.frame.minY > navigationBar.frame.maxY) {
            let fieldIsUnderBar = noteField.exists && noteField.frame.minY <= navigationBar.frame.maxY
            drag(app, from: fieldIsUnderBar ? 0.45 : 0.65, to: fieldIsUnderBar ? 0.65 : 0.45)
            pause(0.4)
        }
        XCTAssertTrue(noteField.waitForExistence(timeout: 2))
        noteField.tap()
        noteField.typeText("Terracotta rooftops over the Tagus.")

        pause(0.5)
        app.buttons["confirm-save-place-button"].tap()
        XCTAssertTrue(app.buttons["Show places and regions"].waitForExistence(timeout: 4))
        pause(0.8)

        // 5. Open newly saved place detail via Explore panel
        app.buttons["Show places and regions"].tap()
        pause(0.7)
        let savedRow = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Alfama Overlook")).firstMatch
        if savedRow.waitForExistence(timeout: 3) {
            savedRow.tap()
            XCTAssertTrue(app.navigationBars["Alfama Overlook"].waitForExistence(timeout: 4))
            pause(0.9)
            app.swipeUp()
            pause(0.8)
            app.navigationBars.buttons.element(boundBy: 0).tap()
            pause(0.5)
        }

        // 6. History tab (Places / Routes toggle) & Offline tab
        app.tabBars.buttons["History"].tap()
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 3))
        pause(0.9)
        let routesButton = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Routes")).firstMatch
        if routesButton.exists {
            routesButton.tap()
            pause(0.7)
            let placesButton = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Places")).firstMatch
            if placesButton.exists {
                placesButton.tap()
                pause(0.6)
            }
        }

        app.tabBars.buttons["Offline"].tap()
        XCTAssertTrue(app.navigationBars["Offline"].waitForExistence(timeout: 3))
        pause(1.0)
    }

    /// Accepts the system location prompt that appears the first time a walk starts.
    private func allowLocationIfPrompted() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.firstMatch
        guard alert.waitForExistence(timeout: 3) else { return }
        for label in ["Allow While Using App", "Allow Once", "Allow"] where alert.buttons[label].exists {
            alert.buttons[label].tap()
            return
        }
    }

    /// Short vertical drag between two normalized heights, gentler than a swipe so it cannot overshoot.
    private func drag(_ app: XCUIApplication, from startY: CGFloat, to endY: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: startY))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: endY))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    private func pause(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }
}
