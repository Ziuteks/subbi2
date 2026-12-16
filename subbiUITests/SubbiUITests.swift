import XCTest

/// Testy interfejsu na telefonie: aplikacja startuje z `-uiTesting` (zob. `TestMode` w subbiApp.swift),
/// czyli z danymi przykładowymi w osobnym magazynie, po polsku, bez serwera i bez animacji startowej.
final class SubbiUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        await MainActor.run {
            app = XCUIApplication()
            app.launchArguments = ["-uiTesting"]
            app.launch()
        }
    }

    @MainActor
    func testHomeScreenAndTabs() {
        XCTAssertTrue(app.staticTexts["Twoje miesięczne wydatki"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Następna płatność"].exists)
        app.tab(1).tap()
        XCTAssertTrue(app.navigationBars["Kalendarz"].waitForExistence(timeout: 5))
        app.tab(2).tap()
        XCTAssertTrue(app.navigationBars["Statystyki"].waitForExistence(timeout: 5))
        app.tab(3).tap()
        XCTAssertTrue(app.navigationBars["Ustawienia"].waitForExistence(timeout: 5))
        app.tab(0).tap()
        XCTAssertTrue(app.staticTexts["Twoje miesięczne wydatki"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testAddSubscriptionWithValidation() {
        app.element("home.add").tap()
        let name = app.textFields["form.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let save = app.buttons["form.save"]
        XCTAssertFalse(save.isEnabled, "pusty formularz nie powinien dać się zapisać")

        name.typeInto("Testowa usługa")
        app.textFields["form.price"].typeInto("10001")
        XCTAssertTrue(app.label(containing: "Maksymalna cena subskrypcji").waitForExistence(timeout: 3))
        XCTAssertFalse(save.isEnabled, "cena powyżej 10 000 blokuje zapis")

        app.textFields["form.price"].replaceText("15")
        XCTAssertTrue(save.isEnabled)
        save.tap()

        app.openSubscriptionsList()
        XCTAssertTrue(app.row("Testowa usługa").waitForExistence(timeout: 5))
    }

    @MainActor
    func testEditFormShowsOnlyFourFieldsAndSavesPrice() {
        app.openSubscriptionsList()
        app.row("Netflix").tap()
        XCTAssertTrue(app.navigationBars["Edytuj subskrypcję"].waitForExistence(timeout: 5))
        for field in ["Nazwa", "Cena", "Okres", "Kategoria"] {
            XCTAssertTrue(app.staticTexts[field].exists, "brak pola \(field)")
        }
        XCTAssertFalse(app.staticTexts["Data pierwszej płatności"].exists)

        app.textFields["form.price"].replaceText("30")
        XCTAssertTrue(app.label(containing: "Zmiana obowiązuje od najbliższej płatności").waitForExistence(timeout: 3))
        app.buttons["form.save"].tap()
        XCTAssertTrue(app.row("Netflix").waitForExistence(timeout: 5))
        XCTAssertTrue(app.row("Netflix").label.contains("30"), "wiersz: \(app.row("Netflix").label)")
    }

    @MainActor
    func testDeactivateAndReactivate() {
        app.openSubscriptionsList()
        app.row("Spotify").press(forDuration: 1.0)
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Dezaktywuj"].tap()
        XCTAssertTrue(app.staticTexts["Nieaktywne subskrypcje"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.row("Spotify").label.contains("Nieaktywna od"))

        app.row("Spotify").tap()
        XCTAssertFalse(app.textFields["form.price"].isEnabled, "cena zablokowana dla nieaktywnej")
        app.navigationBars["Edytuj subskrypcję"].buttons["Anuluj"].tap()

        app.row("Spotify").press(forDuration: 1.0)
        let activate = app.buttons["activate"]
        XCTAssertTrue(activate.waitForExistence(timeout: 5))
        activate.tap()
        XCTAssertTrue(app.staticTexts["Nieaktywne subskrypcje"].waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testDeleteSubscription() {
        app.openSubscriptionsList()
        let youtube = app.row("YouTube")
        XCTAssertTrue(youtube.waitForExistence(timeout: 5))
        youtube.swipeLeft()
        app.buttons["Usuń"].tap()
        XCTAssertTrue(youtube.waitForNonExistence(timeout: 5))
    }
}

/// Test wydajności: czas uruchomienia aplikacji (zimny start, tryb testowy bez animacji startowej).
final class LaunchPerformanceTests: XCTestCase {
    @MainActor
    func testLaunchTime() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            app.launch()
        }
    }
}
