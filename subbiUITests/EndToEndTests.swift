import XCTest

/// Testy E2E: cała aplikacja na telefonie + prawdziwy backend (subbi-backend uruchomiony na Macu).
/// Adres serwera: `TEST_RUNNER_SUBBI_E2E_SERVER=http://<mac>:3000 xcodebuild test …`; bez niego testy są pomijane.
///
/// Aplikacja startuje z `-e2eServer <adres>` (zob. `TestMode`): osobny magazyn danych z przykładowymi
/// subskrypcjami, ekran logowania, token poza Keychainem.
///
/// Każdy test loguje się na własne, puste konto `e2e-<przebieg>-<test>@subbi.test` (hasło `haslo-e2e-123`),
/// założone przed testami przez API (`TEST_RUNNER_SUBBI_E2E_RUN=<przebieg>`). Rejestracji nie da się
/// przejść automatem: pola z `.textContentType(.newPassword)` gubią znaki wpisywane przez XCUITest
/// (automatyczne silne hasło iOS), a schowek nie jest dostępny dla procesu testów.
/// Przy pierwszym logowaniu na puste konto aplikacja wysyła na serwer listę z telefonu – tak samo jak po rejestracji.
/// Zapis na serwerze sprawdzamy, wylogowując się (to czyści telefon) i logując ponownie – wtedy lista
/// pochodzi wyłącznie z backendu.
final class EndToEndTests: XCTestCase {
    private var app: XCUIApplication!
    private var email = ""
    private let password = "haslo-e2e-123"

    override func setUp() async throws {
        continueAfterFailure = false
        let env = ProcessInfo.processInfo.environment
        guard let server = env["SUBBI_E2E_SERVER"], !server.isEmpty, let run = env["SUBBI_E2E_RUN"], !run.isEmpty else {
            throw XCTSkip("brak SUBBI_E2E_SERVER / SUBBI_E2E_RUN – testy E2E pominięte")
        }
        // name = "-[subbiUITests.EndToEndTests testE2EAddSubscription]"
        let test = name.split(separator: " ").last.map { String($0.dropLast()) } ?? "test"
        await MainActor.run {
            email = "e2e-\(run)-\(test.lowercased())@subbi.test"
            app = XCUIApplication()
            app.launchArguments = ["-e2eServer", server]
            app.launch()
        }
    }

    // MARK: - Kroki

    /// Systemowe pytanie o dostęp do sieci lokalnej (pierwsze połączenie z Makiem).
    @MainActor private func allowLocalNetworkIfAsked() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Zezwól", "Allow", "OK"])).firstMatch
        if allow.waitForExistence(timeout: 2) { allow.tap() }
    }

    /// Pierwsze logowanie na puste konto – aplikacja wysyła na serwer swoją listę (6 przykładowych).
    /// Systemowe „Zachować hasło?” po zalogowaniu – zasłania aplikację.
    @MainActor private func dismissSavePasswordIfAsked() {
        let labels = ["Nie teraz", "Not Now"]
        let owners = [XCUIApplication(bundleIdentifier: "com.apple.springboard"), app!]
        // Okno pojawia się kilka sekund po zalogowaniu.
        let deadline = Date.now.addingTimeInterval(12)
        while Date.now < deadline {
            for owner in owners {
                let button = owner.buttons.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
                if button.exists {
                    button.tap()
                    _ = button.waitForNonExistence(timeout: 3)
                    return
                }
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
    }

    @MainActor private func register() {
        let field = app.textFields["login.email"]
        XCTAssertTrue(field.waitForExistence(timeout: 10), "brak ekranu logowania")
        field.typeInto(email)
        let passwordField = app.secureTextFields["login.password"]
        passwordField.typeSecure(password)
        // Klawisz Return wysyła formularz (systemowa podpowiedź haseł potrafi zasłonić przycisk).
        passwordField.typeText("\n")
        allowLocalNetworkIfAsked()
        XCTAssertTrue(app.element("home.add").waitForExistence(timeout: 20), "logowanie nie powiodło się")
        dismissSavePasswordIfAsked()
    }

    /// Wylogowanie (wysyła zaległe zmiany i czyści telefon) i ponowne logowanie – lista pochodzi z serwera.
    @MainActor private func relogin() {
        app.tab(3).tap()
        let logout = app.element("settings.logout")
        XCTAssertTrue(logout.waitForExistence(timeout: 5))
        if !logout.isHittable { app.swipeUp() }
        logout.tap()
        let confirm = app.element("settings.logoutConfirm")
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()

        let email = app.textFields["login.email"]
        XCTAssertTrue(email.waitForExistence(timeout: 15), "nie wylogowano")
        email.typeInto(self.email)
        let passwordField = app.secureTextFields["login.password"]
        passwordField.typeSecure(password)
        // Klawisz Return wysyła formularz (systemowa podpowiedź haseł potrafi zasłonić przycisk).
        passwordField.typeText("\n")
        // Po zalogowaniu aplikacja wraca na ostatnią zakładkę (Ustawienia).
        XCTAssertTrue(app.element("settings.logout").waitForExistence(timeout: 20), "ponowne logowanie nie powiodło się")
        dismissSavePasswordIfAsked()
        app.tab(0).tap()
        XCTAssertTrue(app.element("home.add").waitForExistence(timeout: 5))
    }

    // MARK: - Testy

    @MainActor
    func testE2EFirstLoginUploadsLocalSubscriptions() {
        register()
        relogin()
        app.openSubscriptionsList()
        for name in ["Netflix", "Spotify", "YouTube", "Apple TV+", "iCloud+", "Adobe"] {
            XCTAssertTrue(app.row(name).waitForExistence(timeout: 5), "brak \(name) po ponownym zalogowaniu")
        }
    }

    @MainActor
    func testE2EAddSubscription() {
        register()
        app.element("home.add").tap()
        app.textFields["form.name"].typeInto("E2E Dodana")
        app.textFields["form.price"].typeInto("15")
        app.buttons["form.save"].tap()
        XCTAssertTrue(app.element("home.add").waitForExistence(timeout: 5))

        relogin()
        app.openSubscriptionsList()
        let row = app.row("E2E Dodana")
        XCTAssertTrue(row.waitForExistence(timeout: 5), "dodana subskrypcja nie wróciła z serwera")
        XCTAssertTrue(row.label.contains("15"), "wiersz: \(row.label)")
    }

    @MainActor
    func testE2EUpdateSubscription() {
        register()
        app.openSubscriptionsList()
        app.row("Netflix").tap()
        let price = app.textFields["form.price"]
        XCTAssertTrue(price.waitForExistence(timeout: 5))
        price.replaceText("30")
        let name = app.textFields["form.name"]
        name.replaceText("Netflix Premium")
        app.buttons["form.save"].tap()
        XCTAssertTrue(app.row("Netflix Premium").waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        relogin()
        app.openSubscriptionsList()
        let row = app.row("Netflix Premium")
        XCTAssertTrue(row.waitForExistence(timeout: 5), "zmiana nazwy nie wróciła z serwera")
        XCTAssertTrue(row.label.contains("30"), "nowa cena nie wróciła z serwera, wiersz: \(row.label)")
        XCTAssertFalse(app.row("Netflix").exists)
    }

    @MainActor
    func testE2EDeleteSubscription() {
        register()
        app.openSubscriptionsList()
        app.row("YouTube").tap()
        let delete = app.element("form.delete")
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        app.button(anyOf: ["Usuń", "Delete"]).tap()
        XCTAssertTrue(app.row("YouTube").waitForNonExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        relogin()
        app.openSubscriptionsList()
        XCTAssertTrue(app.row("Netflix").waitForExistence(timeout: 5))
        XCTAssertFalse(app.row("YouTube").exists, "usunięta subskrypcja wróciła z serwera")
    }

    @MainActor
    func testE2EDeactivateSubscription() {
        register()
        app.openSubscriptionsList()
        app.row("Spotify").press(forDuration: 1.0)
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons.matching(NSPredicate(format: "label IN %@", ["Dezaktywuj", "Deactivate"])).firstMatch.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        relogin()
        app.openSubscriptionsList()
        app.row("Spotify").tap()
        let price = app.textFields["form.price"]
        XCTAssertTrue(price.waitForExistence(timeout: 5))
        XCTAssertFalse(price.isEnabled, "po ponownym zalogowaniu Spotify powinno być nieaktywne")
    }
}
