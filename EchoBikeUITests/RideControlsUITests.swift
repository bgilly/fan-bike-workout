import XCTest

/// Rides the app the way a person would. Skips ahead with -skipTo so a run takes minutes, not 36.
final class RideControlsUITests: XCTestCase {
    private func elapsedSeconds(_ app: XCUIApplication) -> Int {
        let clock = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", " / 36:00")).firstMatch
        let part = clock.label.components(separatedBy: " / ")[0].split(separator: ":").compactMap { Int($0) }
        return part.count == 2 ? part[0] * 60 + part[1] : -1
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }

    private func start(_ app: XCUIApplication, _ name: String) {
        let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 20))
        b.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 25))
    }

    func testPauseAndARideThatEndsInTheWarmUp() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "YES"]
        app.launch()
        start(app, "4 hard intervals")
        XCTAssertTrue(app.staticTexts["Warm-up"].exists)
        sleep(2)
        let before = elapsedSeconds(app)
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.staticTexts["Paused"].waitForExistence(timeout: 5))
        sleep(5)
        app.buttons["Resume"].tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(elapsedSeconds(app) - before, 2, "the ride clock must not run while paused")
        app.buttons["Pause"].tap()
        app.buttons["End ride"].tap()
        XCTAssertTrue(app.staticTexts["Not saved · ended during warm-up"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["Progress"].waitForExistence(timeout: 5))
    }

    /// Uses the real store and Apple Health: allow Health, finish a ride, record 57, and see it next time.
    func testFinishARideRecordItAndSaveToHealth() {
        let app = XCUIApplication()
        app.launchArguments = ["-setupDone", "YES", "-bpm", "150", "-skipTo", "2085"]
        app.launch()
        allowHealth(app)
        start(app, "4 hard intervals")
        app.buttons["Higher"].tap()
        app.buttons["Higher"].tap()
        XCTAssertTrue(app.staticTexts["57"].waitForExistence(timeout: 3))
        app.buttons["Pause"].tap(); sleep(3); app.buttons["Resume"].tap()
        XCTAssertTrue(app.staticTexts["Ride done"].waitForExistence(timeout: 100))
        sleep(5); shot(app, "ride-done")
        let saved = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Saved to Apple Health")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 15))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "57 RPM")).firstMatch.exists)
        app.buttons["Done"].tap()

        app.terminate()
        app.launchArguments = ["-setupDone", "YES", "-bpm", "150", "-skipTo", "1800"]
        app.launch()
        start(app, "4 hard intervals")
        XCTAssertTrue(app.staticTexts["Last time: 57 RPM"].waitForExistence(timeout: 5))
    }

    /// Progress > All rides > newest ride > change its RPM; the list shows the new number.
    func testFixAnOldRidesRPM() {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "YES", "-demoDays", "20"]
        app.launch()
        app.buttons["Progress"].tap()
        XCTAssertTrue(app.staticTexts["After 8 weeks"].firstMatch.waitForExistence(timeout: 5))
        app.swipeUp()
        shot(app, "progress-bottom")
        app.buttons["All rides"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", " RPM")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let before = Int(row.label.components(separatedBy: " RPM")[0].split(separator: " ").last.map(String.init)?.filter(\.isNumber) ?? "") ?? -1
        row.tap()
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "tap to change")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        app.buttons["Higher"].tap(); app.buttons["Higher"].tap(); app.buttons["Higher"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "\(before + 3)")).firstMatch.waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "\(before + 3) RPM")).firstMatch.waitForExistence(timeout: 5))
    }

    /// Step 1 of the new-phone check: a real ride saved to Health and copied without heart rate.
    func testNewPhone1Ride() {
        let app = XCUIApplication()
        app.launchArguments = ["-bpm", "150", "-skipTo", "690", "-cloudTestFolder", "cloud"]
        app.launch()
        let all = app.descendants(matching: .any)["Turn On All"].firstMatch
        if all.waitForExistence(timeout: 90) {
            all.tap(); sleep(2); shot(app, "1-after-turn-on")
            app.buttons["Allow"].firstMatch.tap(); sleep(3); shot(app, "2-after-allow")
        }
        start(app, "1 hard interval")
        sleep(8)
        app.buttons["Pause"].tap(); sleep(6); app.buttons["Resume"].tap()
        XCTAssertTrue(app.staticTexts["Ride done"].waitForExistence(timeout: 240))
        sleep(6); shot(app, "3-done")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Saved to Apple Health")).firstMatch.waitForExistence(timeout: 20))
        sleep(4)
    }

    /// On a busy Mac the first tap can land while the sheet is still moving, so it taps until Allow is active.
    private func allowHealth(_ app: XCUIApplication) {
        let all = app.descendants(matching: .any)["Turn On All"].firstMatch
        guard all.waitForExistence(timeout: 90) else { return }
        let allow = app.buttons["UIA.Health.Allow.Button"].firstMatch
        for _ in 0..<10 where !(allow.exists && allow.isEnabled) {
            sleep(3)
            if all.exists { all.tap() }
            sleep(2)
        }
        XCTAssertTrue(allow.isEnabled); shot(app, "health-allowed")
        allow.tap(); sleep(3)
    }

    /// A stranger with no monitor: setup, a slower pace, a first ride, a recorded result.
    func testStrangerWithoutAMonitor() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipTo", "690", "-cloudTestFolder", "stranger"]
        app.launch()
        XCTAssertTrue(app.staticTexts["One workout for your fan bike"].waitForExistence(timeout: 20))
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["Apple Watch can\u{2019}t connect in this version."].waitForExistence(timeout: 5))
        app.buttons["Ride without a monitor"].tap()
        allowHealth(app)
        XCTAssertTrue(app.staticTexts["Choose your steady pace"].waitForExistence(timeout: 10))
        app.buttons["Slower"].tap(); app.buttons["Slower"].tap()
        XCTAssertTrue(app.staticTexts["40"].exists)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["No heart rate monitor · tap to add one"].waitForExistence(timeout: 5))
        start(app, "1 hard interval")
        XCTAssertTrue(app.staticTexts["First time? Start around 45 RPM, then speed up or slow down."].exists)
        XCTAssertFalse(app.staticTexts["HEART RATE"].exists)
        XCTAssertTrue(app.staticTexts["Hold 25 RPM"].waitForExistence(timeout: 60))
        app.buttons["Higher"].tap()
        XCTAssertTrue(app.staticTexts["Ride done"].waitForExistence(timeout: 240))
        sleep(3); shot(app, "stranger-done")
        XCTAssertTrue(app.staticTexts["SEE MORE WITH A HEART RATE MONITOR"].exists)
        XCTAssertFalse(app.staticTexts["No reading"].exists)
        app.buttons["Done"].tap()
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["Progress"].waitForExistence(timeout: 10), "setup shows only once")
    }

    /// An upgrade: rides already here, so no setup; Health permission is asked again for reading.
    func testUpgradeWithRides() {
        let app = XCUIApplication()
        app.launchArguments = ["-cloudTestFolder", "upgrade"]
        app.launch()
        allowHealth(app)
        XCTAssertTrue(app.buttons["Progress"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["One workout for your fan bike"].exists)
        sleep(20)
    }
}
