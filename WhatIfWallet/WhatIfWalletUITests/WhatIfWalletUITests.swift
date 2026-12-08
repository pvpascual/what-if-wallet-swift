import XCTest

/// Smoke test: launch → dismiss onboarding → Home renders with its tabs (TRD Section 11).
final class WhatIfWalletUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testOnboardingThenHomeTabs() throws {
        let app = XCUIApplication()
        // Fresh, in-memory state: onboarding shows and no saved data leaks between runs.
        app.launchArguments += ["-UITestInMemoryStore", "-UITestResetOnboarding"]
        app.launch()

        let skip = app.buttons["Skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10), "Onboarding should appear on first launch")
        skip.tap()

        let tabBar = app.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 5))
        for tab in ["Home", "History", "Watchlist", "Settings"] {
            XCTAssertTrue(tabBar.buttons[tab].exists, "Missing \(tab) tab")
        }
        let retrospectiveCard = app.descendants(matching: .any)["entry-retrospective"]
        XCTAssertTrue(retrospectiveCard.waitForExistence(timeout: 5), "Home should show the retrospective entry card")

        tabBar.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["No saved scenarios yet"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testLaunchPerformance() throws {
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            let app = XCUIApplication()
            app.launchArguments += ["-UITestInMemoryStore", "-hasCompletedOnboarding", "YES"]
            app.launch()
        }
    }
}
