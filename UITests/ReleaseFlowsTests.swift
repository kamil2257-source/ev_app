import XCTest

final class ReleaseFlowsTests: XCTestCase {
    private var app: XCUIApplication!
    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["--ev-ui-test", "-AppleLanguages", "(pl)", "-AppleLocale", "pl_PL"]
        app.launchEnvironment["EV_UI_TEST_ID"] = UUID().uuidString
        app.launch()
    }
    private func reveal(_ element: XCUIElement) {
        for _ in 0..<8 {
            if element.exists && element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.exists && element.isHittable, "Brak elementu: \(element)")
    }
    private func selectTab(_ name: String) {
        let button = app.tabBars.buttons[name]
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        // The first simulator launch can still be finishing a system transition.
        // Confirm the navigation actually happened before inspecting the new screen.
        for _ in 0..<3 {
            if button.isSelected { return }
            button.tap()
            let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: button)
            if XCTWaiter.wait(for: [selected], timeout: 10) == .completed { return }
        }
        XCTFail("Nie udało się otworzyć zakładki: " + name)
    }
    private func firstDayKey() -> String {
        let parts = Calendar.current.dateComponents([.year, .month], from: Date())
        return String(format: "%04d-%02d-01", parts.year!, parts.month!)
    }
    func testReleaseAndDirectTabsAreVisible() {
        let version = app.staticTexts["release-version"]
        XCTAssertTrue(version.waitForExistence(timeout: 10))
        let expectedVersion = Bundle(for: Self.self).object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        XCTAssertNotNil(expectedVersion)
        XCTAssertEqual(version.label, "EV app iOS " + (expectedVersion ?? "missing"))
        XCTAssertTrue(app.tabBars.buttons["Godziny"].exists)
        XCTAssertTrue(app.tabBars.buttons["Kalendarz"].exists)
        selectTab("Godziny")
        XCTAssertTrue(app.buttons["hours-pdf"].waitForExistence(timeout: 5))
        app.buttons["workspace-Dom"].tap()
        waitForSelection(app.buttons["workspace-Dom"])
        XCTAssertTrue(app.tabBars.buttons["Sejf"].waitForExistence(timeout: 10))
        app.buttons["workspace-Praca"].tap()
        waitForSelection(app.buttons["workspace-Praca"])
        XCTAssertTrue(app.tabBars.buttons["Godziny"].waitForExistence(timeout: 10))
    }
    func testHoursDescriptionCanBeSavedAndReopened() {
        selectTab("Godziny")
        let day = app.buttons["hours-day-" + firstDayKey()]
        reveal(day); day.tap()
        let note = app.descendants(matching: .any).matching(identifier: "hours-note").firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        note.tap(); note.typeText("Montaż kamer — opis testowy")
        if app.buttons["Gotowe"].exists { app.buttons["Gotowe"].tap() }
        app.navigationBars.buttons["Zapisz"].tap()
        XCTAssertTrue(day.waitForExistence(timeout: 5)); day.tap()
        XCTAssertEqual(note.value as? String, "Montaż kamer — opis testowy")
        app.navigationBars.buttons["Anuluj"].tap()
    }
    func testCalendarCreatesTaskOnSelectedDay() {
        selectTab("Kalendarz")
        let day = app.buttons["calendar-day-" + firstDayKey()]
        XCTAssertTrue(day.waitForExistence(timeout: 5)); day.tap()
        let add = app.buttons["calendar-add-task"]
        reveal(add); add.tap()
        let title = app.textFields["record-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5)); title.tap(); title.typeText("Plan testowy kalendarza")
        if app.buttons["Gotowe"].exists { app.buttons["Gotowe"].tap() }
        app.navigationBars.buttons["Zapisz"].tap()
        let row = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Plan testowy kalendarza")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        let marker = app.buttons["calendar-day-" + firstDayKey()]
        for _ in 0..<8 {
            if marker.exists && marker.isHittable { break }
            app.swipeDown()
        }
        XCTAssertTrue(marker.exists)
        XCTAssertTrue(marker.label.contains("zaplanowane wpisy: 1"))
    }
    func testEstimateCanBeCreatedFromDashboard() {
        createEstimate(buttonID: "record-create-inline", name: "Kosztorys z listy")
    }
    func testEstimateCanBeCreatedFromToolbar() {
        createEstimate(buttonID: "record-create-toolbar", name: "Kosztorys z paska")
    }
    private func createEstimate(buttonID: String, name: String) {
        let estimates = app.buttons["Wyceny i kosztorysy"]
        reveal(estimates); estimates.tap()
        XCTAssertTrue(app.navigationBars["Wyceny"].waitForExistence(timeout: 10))
        let add = app.buttons[buttonID]
        XCTAssertTrue(add.waitForExistence(timeout: 10)); reveal(add)
        for identifier in ["workspace-Dom", "workspace-Praca"] {
            let module = app.buttons[identifier]
            XCTAssertTrue(module.exists)
            XCTAssertFalse(add.frame.intersects(module.frame), "Przełącznik modułu zasłania przycisk dodawania: " + identifier)
        }
        add.tap()
        let title = app.textFields["record-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10)); title.tap(); title.typeText(name)
        if app.buttons["Gotowe"].exists { app.buttons["Gotowe"].tap() }
        app.navigationBars.buttons["Zapisz"].tap()
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 10))
    }
    private func waitForSelection(_ button: XCUIElement) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Wybrany"), object: button)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 10), .completed)
    }
    func testFinanceEntryCanBeSavedAndReopened() {
        app.buttons["workspace-Dom"].tap()
        waitForSelection(app.buttons["workspace-Dom"])
        selectTab("Finanse")
        let add = app.buttons["finance-add-expense"]
        reveal(add); add.tap()
        let title = app.textFields["finance-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
                // Existing default description can be replaced using the text field's value length.
        let old = title.value as? String ?? ""
        title.tap(); title.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + "Zakupy testowe")
        let amount = app.textFields["finance-amount"]
        amount.tap(); amount.typeText("123,45")
        app.navigationBars.buttons["Zapisz"].tap()
        let row = app.buttons.containing(.staticText, identifier: "Zakupy testowe").firstMatch
        reveal(row); row.tap()
        XCTAssertEqual(app.textFields["finance-title"].value as? String, "Zakupy testowe")
        XCTAssertEqual(app.textFields["finance-amount"].value as? String, "123.45")
        app.navigationBars.buttons["Anuluj"].tap()
    }
    func testNotebookCreatesNumberedNote() {
        app.buttons["workspace-Dom"].tap()
        waitForSelection(app.buttons["workspace-Dom"])
        selectTab("Notatnik")
        let add = app.buttons["note-new"]
        XCTAssertTrue(add.waitForExistence(timeout: 10)); add.tap()
        let title = app.textFields["note-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10)); title.tap(); title.typeText("Lista prezentów")
        let body = app.textViews["note-body"]
        XCTAssertTrue(body.waitForExistence(timeout: 5)); body.tap(); body.typeText("Szalik dla mamy")
        app.buttons["note-save"].tap()
        XCTAssertTrue(app.buttons["note-share"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["Lista prezentów"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Notatka 1"].exists || app.staticTexts["1"].exists)
    }
    func testNotebookNoteCanBeDeleted() {
        app.buttons["workspace-Dom"].tap()
        waitForSelection(app.buttons["workspace-Dom"])
        selectTab("Notatnik")
        let add = app.buttons["note-new"]
        XCTAssertTrue(add.waitForExistence(timeout: 10)); add.tap()
        let title = app.textFields["note-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10)); title.tap(); title.typeText("Notatka do usunięcia")
        app.buttons["note-save"].tap()
        let more = app.buttons["Więcej"]
        XCTAssertTrue(more.waitForExistence(timeout: 10)); more.tap()
        let remove = app.buttons["Usuń notatkę"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5)); remove.tap()
        let confirm = app.sheets.buttons["Usuń"].exists ? app.sheets.buttons["Usuń"] : app.buttons["Usuń"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5)); confirm.tap()
        XCTAssertTrue(app.buttons["note-new"].waitForExistence(timeout: 10))
        // Zamknięcie ekranu nie może odtworzyć usuniętej notatki (błąd 3.1.0).
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.staticTexts["Notatka do usunięcia"])
        XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 5), .completed, "Usunięta notatka wróciła na listę")
    }
    func testMealPlanCanBeProposedAndSentToShoppingList() {
        app.buttons["workspace-Dom"].tap()
        waitForSelection(app.buttons["workspace-Dom"])
        let meals = app.buttons["open-meals"]
        reveal(meals); meals.tap()
        let propose = app.buttons["meal-propose"]
        XCTAssertTrue(propose.waitForExistence(timeout: 10)); propose.tap()
        if app.alerts.buttons["OK"].waitForExistence(timeout: 5) { app.alerts.buttons["OK"].tap() }
        XCTAssertTrue(app.buttons["meal-dish"].firstMatch.waitForExistence(timeout: 10))
        let shuffle = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Zamienniki")).firstMatch
        XCTAssertTrue(shuffle.waitForExistence(timeout: 5)); shuffle.tap()
        let offer = app.buttons["meal-offer"].firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 10)); offer.tap()
        if app.alerts.buttons["OK"].waitForExistence(timeout: 5) { app.alerts.buttons["OK"].tap() }
        let toShopping = app.buttons["meal-to-shopping"]
        reveal(toShopping); toShopping.tap()
        XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Lista zakupów: dodano")).firstMatch.waitForExistence(timeout: 10))
        app.alerts.buttons["OK"].tap()
    }
    func testTaskRowCheckboxMarksTaskDone() {
        app.buttons["workspace-Dom"].tap()
        waitForSelection(app.buttons["workspace-Dom"])
        let tasks = app.buttons["open-tasks"]
        reveal(tasks); tasks.tap()
        let add = app.buttons["record-create-toolbar"]
        XCTAssertTrue(add.waitForExistence(timeout: 10)); add.tap()
        let title = app.textFields["record-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10)); title.tap(); title.typeText("Zadanie z polem wykonania")
        if app.buttons["Gotowe"].exists { app.buttons["Gotowe"].tap() }
        app.navigationBars.buttons["Zapisz"].tap()
        let done = app.buttons["row-done-Zadanie z polem wykonania"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        XCTAssertEqual(done.label, "Oznacz jako wykonane")
        done.tap()
        // Wykonane zadanie znika z listy Zadania i trafia do Historii zadań, skąd można je przywrócić.
        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: gone, object: done)], timeout: 10), .completed)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let history = app.buttons["open-history"]
        reveal(history); history.tap()
        let inHistory = app.buttons["row-done-Zadanie z polem wykonania"]
        XCTAssertTrue(inHistory.waitForExistence(timeout: 10))
        XCTAssertEqual(inHistory.label, "Oznacz jako niewykonane")
        inHistory.tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: gone, object: inHistory)], timeout: 10), .completed)
    }
    override func tearDownWithError() throws {
        if let app, (testRun?.failureCount ?? 0) > 0 {
            let screenshot = XCTAttachment(screenshot: app.screenshot())
            screenshot.name = name + " — ekran błędu"; screenshot.lifetime = .keepAlways; add(screenshot)
            let hierarchy = XCTAttachment(string: app.debugDescription)
            hierarchy.name = name + " — drzewo interfejsu"; hierarchy.lifetime = .keepAlways; add(hierarchy)
            print("EV_UI_FAILURE_BEGIN " + name + "\n" + app.debugDescription + "\nEV_UI_FAILURE_END")
        }
        app?.terminate()
    }

}
