import XCTest

/// Testy E2E: cała aplikacja na telefonie + prawdziwy backend (subbi-backend uruchomiony na Macu).
///
/// Adres serwera pochodzi ze zmiennej `SUBBI_E2E_SERVER` ustawionej we wspólnym schemacie `subbi`
/// (Edit Scheme → Test → Arguments). Przed pierwszym testem serwer jest „budzony” (`GET /health`, do 90 s –
/// darmowy hosting usypia go po bezczynności). Gdy nie odpowiada, testy są pomijane z komunikatem.
///
/// Aplikacja startuje z `-e2eServer <adres> -e2eAccount <e-mail> <hasło>` (zob. `TestMode`): osobny magazyn
/// danych z przykładowymi subskrypcjami, token poza Keychainem, a nowe konto rejestruje sama aplikacja przez
/// `AuthStore.register` – formularza rejestracji nie da się wypełnić automatem (pola `.newPassword` gubią
/// znaki wpisywane przez XCUITest). Po rejestracji na puste konto aplikacja wysyła na serwer 6 subskrypcji z telefonu.
/// Zapis na serwerze sprawdzamy, wylogowując się (to czyści telefon) i logując ponownie przez formularz –
/// wtedy lista pochodzi wyłącznie z backendu.
final class EndToEndTests: XCTestCase {
    private var app: XCUIApplication!
    private var email = ""
    private let password = "haslo-e2e-123"
    /// Czy serwer odpowiedział już w tym przebiegu (budzimy go tylko raz).
    nonisolated(unsafe) private static var serverAwake = false

    override func setUp() async throws {
        continueAfterFailure = false
        guard let server = ProcessInfo.processInfo.environment["SUBBI_E2E_SERVER"], !server.isEmpty else {
            throw XCTSkip("brak SUBBI_E2E_SERVER w schemacie – testy E2E pominięte")
        }
        try await Self.wakeUp(server)
        await MainActor.run {
            email = "e2e-\(UUID().uuidString.prefix(8).lowercased())@subbi.test"
            app = XCUIApplication()
            app.launchArguments = ["-e2eServer", server, "-e2eAccount", email, password]
            app.launch()
        }
    }

    /// Czeka, aż backend odpowie na `GET /health` (uśpiony serwer na Renderze budzi się do ~1 min).
    private static func wakeUp(_ server: String) async throws {
        guard !serverAwake else { return }
        guard let url = URL(string: server + "/health") else { throw XCTSkip("nieprawidłowy adres serwera: \(server)") }
        var request = URLRequest(url: url, timeoutInterval: 90)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            serverAwake = true
        } catch {
            throw XCTSkip("backend \(server) nie odpowiada (\(error.localizedDescription)) – testy E2E pominięte")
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
    @MainActor private func dismissSavePasswordIfAsked(timeout: TimeInterval = 12) {
        let labels = ["Nie teraz", "Not Now"]
        let owners = [XCUIApplication(bundleIdentifier: "com.apple.springboard"), app!]
        // Okno pojawia się kilka sekund po zalogowaniu.
        let deadline = Date.now.addingTimeInterval(timeout)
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

    /// Czeka, aż aplikacja zarejestruje konto testowe; bez połączenia z backendem pomija test.
    @MainActor private func register() throws {
        allowLocalNetworkIfAsked()
        if app.element("home.add").waitForExistence(timeout: 20) { return }
        if app.label(containing: "połączyć się z serwerem").exists || app.label(containing: "connect to the server").exists {
            throw XCTSkip("backend nie odpowiada – uruchom go (npm run dev w subbi-backend) i powtórz testy E2E")
        }
        XCTFail("rejestracja konta testowego nie powiodła się")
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
        // Okno „Zachować hasło?” bywa spóźnione i przechwytuje dotknięcie – wtedy zamykamy je i próbujemy znowu.
        for _ in 0..<3 {
            app.tab(0).tap()
            if app.element("home.add").waitForExistence(timeout: 5) { return }
            dismissSavePasswordIfAsked(timeout: 3)
        }
        XCTFail("nie udało się wrócić na ekran główny")
    }

    // MARK: - Testy

    @MainActor
    func testE2ERegisterUploadsLocalSubscriptions() throws {
        try register()
        relogin()
        app.openSubscriptionsList()
        for name in ["Netflix", "Spotify", "YouTube", "Apple TV+", "iCloud+", "Adobe"] {
            XCTAssertTrue(app.row(name).waitForExistence(timeout: 5), "brak \(name) po ponownym zalogowaniu")
        }
    }

    @MainActor
    func testE2EAddSubscription() throws {
        try register()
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
    func testE2EUpdateSubscription() throws {
        try register()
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
    func testE2EDeleteSubscription() throws {
        try register()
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
    func testE2EDeactivateSubscription() throws {
        try register()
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
