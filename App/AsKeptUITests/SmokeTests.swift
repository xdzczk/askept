import XCTest
#if os(iOS)
import UIKit
#endif

@MainActor
final class SmokeTests: XCTestCase {
    private let sampleInvoice = "document-00000000-0063-7000-8000-000000000000"
    #if os(macOS)
    private var runningApp: XCUIApplication?
    #endif

    func testFirstLaunchShowsTheThreeChoices() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["The living record of your home."].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Your record stays on this device."].exists)
        XCTAssertTrue(element("createProperty", in: app).exists)
        XCTAssertTrue(element("restoreArchive", in: app).exists)
        XCTAssertTrue(element("exploreSample", in: app).exists)
    }

    #if os(iOS)
    func testFirstRunActionsAreReachableAtAccessibilityTextSize() {
        let app = launch(arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        app.swipeUp()
        tap("createProperty", in: app)
        XCTAssertTrue(app.textFields["propertyName"].waitForExistence(timeout: 6))
    }
    #endif

    func testCreatePropertyComponentEventAndRule() {
        #if os(macOS)
        let app = launch(arguments: ["--test-short-window"])
        #else
        let app = launch()
        #endif
        tap("createProperty", in: app)
        enter("Oak House", in: app.textFields["propertyName"])
        XCTAssertTrue(element("saveProperty", in: app).isEnabled)
        tap("saveProperty", in: app)
        XCTAssertTrue(app.textFields["propertyName"].waitForNonExistence(timeout: 10))
        open("Property", icon: "house", in: app)
        tap("propertyComponents", in: app)
        tap("addComponent", in: app)
        enter("Hall fixture", in: app.textFields["componentName"])
        tap("saveComponent", in: app)
        XCTAssertTrue(app.textFields["componentName"].waitForNonExistence(timeout: 10))
        tap("componentRow", in: app)
        XCTAssertTrue(element("componentIdentity", in: app).waitForExistence(timeout: 6))
        tap("componentActions", in: app)
        tapText("Delete component…", in: app)
        tapText("Cancel", in: app)
        XCTAssertTrue(element("componentIdentity", in: app).exists)

        open("Timeline", icon: "clock", in: app)
        tap("logEvent", in: app)
        enter("Repainted the hall", in: app.textFields["eventTitle"])
        tap("saveEvent", in: app)
        let event = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "timeline-", "Repainted the hall"
        )).firstMatch
        tapElement(event)
        XCTAssertTrue(element("eventDetail", in: app).waitForExistence(timeout: 10))

        open("Property", icon: "house", in: app)
        #if os(iOS)
        if app.navigationBars["Hall fixture"].exists {
            tapElement(app.navigationBars["Hall fixture"].buttons["Components"])
        }
        tapElement(app.navigationBars["Components"].buttons["Oak House"])
        #endif
        tap("propertyRules", in: app)
        tap("addRule", in: app)
        enter("Inspect the hall", in: app.textFields["ruleTitle"])
        #if os(iOS)
        app.swipeUp()
        app.swipeUp()
        #endif
        XCTAssertTrue(element("rulePreview", in: app).exists)
        tap("saveRule", in: app)
        tap("ruleRow", in: app)
        tapElement(app.buttons["Log work for Inspect the hall"])
        XCTAssertTrue(app.textFields["eventTitle"].waitForExistence(timeout: 6))
        tap("saveEvent", in: app)
        XCTAssertTrue(app.textFields["eventTitle"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(element("ruleLastDone", in: app).waitForExistence(timeout: 6))
    }

    func testSampleSearchNavigatesToComponentAndDocuments() {
        let app = launch()
        tap("exploreSample", in: app)
        open("Search", icon: "magnifyingglass", in: app)
        let query = element("searchField", in: app)
        enter("Comfo", in: query)
        tap("search-result-component", in: app)
        XCTAssertTrue(element("componentIdentity", in: app).waitForExistence(timeout: 6))
        open("Documents", icon: "doc", in: app)
        tap(sampleInvoice, in: app)
        tap("previewDocument", in: app)
        tap("closeDocumentPreview", in: app)
        XCTAssertTrue(element("previewDocument", in: app).waitForExistence(timeout: 6))
    }

    func testHeldRecordShowsHistoryAndHidesWriteControls() {
        let app = launch(arguments: ["--test-held-record"])
        XCTAssertTrue(element("heldMaintenanceNotice", in: app).waitForExistence(timeout: 20))
        XCTAssertFalse(app.staticTexts["All clear"].exists)
        open("Property", icon: "house", in: app)
        XCTAssertTrue(element("propertyComponents", in: app).waitForExistence(timeout: 10))
        XCTAssertFalse(element("dossierMaintenance", in: app).exists)
        XCTAssertFalse(element("dossierNextMaintenance", in: app).exists)
        open("Timeline", icon: "clock", in: app)
        XCTAssertFalse(element("logEvent", in: app).exists)
        open("Documents", icon: "doc", in: app)
        XCTAssertFalse(element("attachDocument", in: app).exists)
        tap(sampleInvoice, in: app)
        XCTAssertTrue(element("previewDocument", in: app).exists)
        XCTAssertFalse(app.buttons["Edit details"].exists)
    }

    func testUnavailablePropertyShowsRecoveryAndKeepsTheRecordSwitcher() {
        let app = launch(arguments: ["--test-unavailable-record"])
        #if os(iOS)
        reviewDestination("Property", icon: "house", in: app)
        #endif
        chooseProperty("00000000-0000-4000-8000-000000000001", named: "00000000-0000-4000-8000-000000000001", in: app)
        XCTAssertTrue(element("retryUnavailableProperty", in: app).waitForExistence(timeout: 20))
        XCTAssertTrue(element("propertySwitcher", in: app).exists)
        XCTAssertFalse(app.staticTexts["All clear"].exists)
        tap("retryUnavailableProperty", in: app)
        XCTAssertTrue(element("retryUnavailableProperty", in: app).waitForExistence(timeout: 6))
        chooseProperty("00000000-0001-7000-8000-000000000000", named: "Brīvības nams", in: app)
        XCTAssertTrue(element("retryUnavailableProperty", in: app).waitForNonExistence(timeout: 6))
    }

    func testBrandReviewScreens() {
        let app = launch()
        XCTAssertTrue(app.staticTexts["The living record of your home."].waitForExistence(timeout: 20))
        capture("first-launch", in: app)
        tap("exploreSample", in: app)
        XCTAssertTrue(element("nowPropertyHeading", in: app).waitForExistence(timeout: 12), "The sample property heading did not appear")
        capture("now-light", in: app)

        reviewDestination("Property", icon: "house", in: app)
        XCTAssertTrue(element("propertyComponents", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(element("dossierNextMaintenance", in: app).exists)
        capture("property", in: app)
        tap("propertyComponents", in: app)
        tap("componentRow", in: app)
        XCTAssertTrue(element("componentIdentity", in: app).waitForExistence(timeout: 10))
        capture("component", in: app)

        reviewDestination("Timeline", icon: "clock", in: app)
        XCTAssertTrue(element("logEvent", in: app).waitForExistence(timeout: 10))
        capture("timeline", in: app)

        reviewDestination("Documents", icon: "doc", in: app)
        XCTAssertTrue(element(sampleInvoice, in: app).waitForExistence(timeout: 10))
        capture("documents", in: app)

        reviewDestination("Search", icon: "magnifyingglass", in: app)
        let search = element("searchField", in: app)
        enter("Comfo", in: search)
        XCTAssertTrue(element("search-result-component", in: app).waitForExistence(timeout: 10))
        #if os(iOS)
        if app.keyboards.firstMatch.exists { search.typeText("\n") }
        #endif
        capture("search", in: app)
    }

    func testDarkAppearanceShowsSampleProperty() {
        let app = launch(arguments: ["--test-dark-appearance"])
        tap("exploreSample", in: app)
        XCTAssertTrue(element("nowPropertyHeading", in: app).waitForExistence(timeout: 12), "The sample property heading did not appear")
        capture("now-dark", in: app)
        #if os(macOS)
        reviewDestination("Property", icon: "house", in: app)
        XCTAssertTrue(element("propertyComponents", in: app).waitForExistence(timeout: 10))
        capture("property-dark", in: app)
        #endif
    }

    #if os(macOS)
    func testLibraryWindowsKeepIndependentDestinations() {
        let app = launch()
        tap("exploreSample", in: app)
        XCTAssertTrue(element("nowPropertyHeading", in: app).waitForExistence(timeout: 12))
        let original = libraryWindow(in: app)
        let originalID = original.identifier
        open("Timeline", icon: "clock", in: app)
        XCTAssertTrue(original.descendants(matching: .any).matching(identifier: "logEvent").firstMatch.exists)
        foreground(app)
        app.typeKey("n", modifierFlags: .command)
        let second = libraryWindows(in: app).matching(NSPredicate(format: "identifier != %@", originalID)).firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 10), "The native New Window command did not open a second library window")
        XCTAssertTrue(second.descendants(matching: .any).matching(identifier: "nowPropertyHeading").firstMatch.waitForExistence(timeout: 12))
        let first = libraryWindows(in: app).matching(identifier: originalID).firstMatch
        XCTAssertTrue(first.descendants(matching: .any).matching(identifier: "logEvent").firstMatch.exists)
    }
    #endif

    #if os(iOS)
    func testIPadPropertyOverview() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout") }
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = launch()
        tap("exploreSample", in: app)
        XCTAssertTrue(element("nowPropertyHeading", in: app).waitForExistence(timeout: 12))
        capture("now-portrait", in: app)
        reviewDestination("Property", icon: "house", in: app)
        XCTAssertTrue(element("propertyComponents", in: app).waitForExistence(timeout: 10))
        XCTAssertTrue(element("sidebar-house", in: app).exists)
        capture("property-portrait", in: app)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(element("sidebar-house", in: app).exists)
        XCTAssertTrue(element("propertyComponents", in: app).exists)
        capture("property-landscape", in: app)
        reviewDestination("Now", icon: "calendar.badge.clock", in: app)
        XCTAssertTrue(element("nowPropertyHeading", in: app).waitForExistence(timeout: 10))
        capture("now-landscape", in: app)
    }

    func testIPadResizedWindowKeepsThePropertyDossierReachable() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad layout") }
        XCUIDevice.shared.orientation = .portrait
        let app = launch()
        tap("exploreSample", in: app)
        XCTAssertTrue(element("nowPropertyHeading", in: app).waitForExistence(timeout: 12))
        if !app.tabBars.buttons["Property"].exists {
            let corner = app.coordinate(withNormalizedOffset: CGVector(dx: 0.993, dy: 0.993))
            let compact = app.coordinate(withNormalizedOffset: CGVector(dx: 0.47, dy: 0.76))
            corner.press(forDuration: 0.15, thenDragTo: compact)
        }
        let property = app.tabBars.buttons["Property"]
        XCTAssertTrue(property.waitForExistence(timeout: 8))
        tapElement(property)
        XCTAssertTrue(element("propertyComponents", in: app).waitForExistence(timeout: 10))
        capture("property-compact", in: app)
    }
    #endif

    private func reviewDestination(_ title: String, icon: String, in app: XCUIApplication) {
        if app.tabBars.buttons[title].exists {
            tapElement(app.tabBars.buttons[title])
        } else {
            tap("sidebar-\(icon)", in: app)
        }
    }

    private func capture(_ name: String, in app: XCUIApplication) {
        #if os(macOS)
        let window = libraryWindow(in: app)
        XCTAssertTrue(window.waitForExistence(timeout: 8))
        let screenshot = window.screenshot()
        #else
        let screenshot = XCUIScreen.main.screenshot()
        #endif
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch(arguments: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        // AppKit pairs each dashed argument with the one after it and opens any argument left over as a file,
        // and a launch that opens a file skips the library window. Defaults pairs go first and flags last.
        var launchArguments = ["-remindersEnabled", "NO"] + arguments + ["--temporary-library"]
        #if os(macOS)
        // Every launch starts from the default window, whatever windows an earlier run left in saved state.
        launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-NSTreatUnknownArgumentsAsOpen", "NO"] + launchArguments
        #endif
        app.launchArguments = launchArguments
        app.launch()
        #if os(macOS)
        runningApp = app
        foreground(app)
        if !libraryWindow(in: app).waitForExistence(timeout: 10) {
            // The hosted log is the only record of what the runner exposed, so the failure carries it.
            XCTFail("The library window did not appear. Accessibility hierarchy:\n\(app.debugDescription)")
        }
        #endif
        return app
    }

    #if os(macOS)
    private func foreground(_ app: XCUIApplication, reactivate: Bool = false) {
        if reactivate || app.state != .runningForeground { app.activate() }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5), "The test app could not become foreground")
    }

    private func libraryWindows(in app: XCUIApplication) -> XCUIElementQuery {
        // The app assigns `library-AppWindow-` when SwiftUI has not supplied it.
        // An inactive library window can also be exposed as a dialog rather than a window.
        app.children(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ OR (title == %@ AND (elementType == %d OR elementType == %d))",
            "library-AppWindow-", "AsKept",
            XCUIElement.ElementType.window.rawValue, XCUIElement.ElementType.dialog.rawValue
        ))
    }

    private func libraryWindow(in app: XCUIApplication) -> XCUIElement {
        libraryWindows(in: app).firstMatch
    }
    #endif

    private func open(_ title: String, icon: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        #if os(macOS)
        tap("sidebar-\(icon)", in: app, file: file, line: line)
        #else
        tapElement(app.tabBars.buttons[title], file: file, line: line)
        #endif
    }

    private func enter(_ text: String, in field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        tapElement(field, file: file, line: line)
        field.typeText(text)
        if field.value as? String != text {
            // A keyboard interruption can drop the end of the string. Replace what landed.
            if let existing = field.value as? String, !existing.isEmpty {
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count))
            }
            field.typeText(text)
        }
        XCTAssertEqual(field.value as? String, text, file: file, line: line)
    }

    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func tap(_ id: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        tapElement(element(id, in: app), file: file, line: line)
    }

    private func chooseProperty(_ id: String, named title: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        tap("propertySwitcher", in: app, file: file, line: line)
        let identified = element("propertyOption-\(id)", in: app)
        let menuItem = app.menuItems[title].firstMatch
        let button = app.buttons[title].firstMatch
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline {
            if ready(identified) {
                tapElement(identified, file: file, line: line)
                return
            }
            if ready(menuItem) {
                tapElement(menuItem, file: file, line: line)
                return
            }
            if ready(button), button.identifier != "propertySwitcher" {
                tapElement(button, file: file, line: line)
                return
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        tapElement(identified, file: file, line: line)
    }

    private func tapText(_ title: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let menuItem = app.menuItems[title].firstMatch
        let button = control(.button, titled: title, in: app)
        let text = control(.staticText, titled: title, in: app)
        let deadline = Date().addingTimeInterval(8)
        while Date() < deadline {
            if ready(menuItem) {
                tapElement(menuItem, file: file, line: line)
                return
            }
            if ready(button) {
                tapElement(button, file: file, line: line)
                return
            }
            if ready(text) {
                tapElement(text, file: file, line: line)
                return
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        tapElement(button.exists ? button : text, file: file, line: line)
    }

    private func control(_ type: XCUIElement.ElementType, titled title: String, in app: XCUIApplication) -> XCUIElement {
        #if os(macOS)
        // A Mac with a Touch Bar repeats alert buttons there, and those copies cannot be clicked.
        let outsideTouchBar = app.children(matching: .any).matching(NSPredicate(
            format: "elementType != %d", XCUIElement.ElementType.touchBar.rawValue
        ))
        return outsideTouchBar.descendants(matching: type)[title].firstMatch
        #else
        return app.descendants(matching: type)[title].firstMatch
        #endif
    }

    private func ready(_ item: XCUIElement) -> Bool {
        guard item.exists else { return false }
        #if os(macOS)
        return item.isHittable
        #else
        return true
        #endif
    }

    private func tapElement(_ item: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(item.waitForExistence(timeout: 20), "Missing \(item)", file: file, line: line)
        guard item.exists else { return }
        #if os(macOS)
        if !item.isHittable, let runningApp { foreground(runningApp, reactivate: true) }
        if !item.isHittable {
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: item)
            _ = XCTWaiter.wait(for: [ready], timeout: 2)
        }
        XCTAssertTrue(item.isHittable, "The element exists but its window did not provide a hit point", file: file, line: line)
        item.click()
        #else
        item.tap()
        #endif
    }
}
