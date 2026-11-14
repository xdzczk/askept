import XCTest

final class SmokeTests: XCTestCase {
    func testFirstLaunchShowsTheThreeChoices() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("askept-ui-smoke", isDirectory: true)
        try? FileManager.default.removeItem(at: root)
        let app = XCUIApplication()
        app.launchArguments = ["--library", root.path]
        app.launch()
        XCTAssertTrue(app.staticTexts["The record stays on this device."].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Create a property"].exists)
        XCTAssertTrue(app.buttons["Restore from an .askept file"].exists)
        XCTAssertTrue(app.buttons["Explore the sample property"].exists)
    }
}
