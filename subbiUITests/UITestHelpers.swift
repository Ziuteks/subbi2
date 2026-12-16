import XCTest

extension XCUIApplication {
    /// Element o danym identyfikatorze dostępności (dowolnego typu).
    func element(_ id: String) -> XCUIElement {
        descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Wiersz listy „Moje subskrypcje” (`row.<nazwa>`).
    func row(_ name: String) -> XCUIElement { element("row.\(name)") }

    /// Element, którego etykieta zawiera tekst.
    func label(containing text: String) -> XCUIElement {
        descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Przycisk o jednej z etykiet (polska lub angielska wersja interfejsu).
    func button(anyOf labels: [String]) -> XCUIElement {
        buttons.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
    }

    func openSubscriptionsList(file: StaticString = #filePath, line: UInt = #line) {
        let link = element("home.subscriptions")
        XCTAssertTrue(link.waitForExistence(timeout: 10), "brak przycisku listy subskrypcji", file: file, line: line)
        link.tap()
        XCTAssertTrue(navigationBars.firstMatch.waitForExistence(timeout: 5), file: file, line: line)
    }

    /// Zakładka według pozycji (0 główna, 1 kalendarz, 2 statystyki, 3 ustawienia) – niezależnie od języka.
    func tab(_ index: Int) -> XCUIElement { tabBars.firstMatch.buttons.element(boundBy: index) }
}

extension XCUIElement {
    /// Czyści pole i wpisuje tekst. Dotknięcie przy prawej krawędzi ustawia kursor za tekstem
    /// (pola formularza są wyrównane do prawej), więc kasowanie usuwa cały tekst.
    func replaceText(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        let current = value as? String ?? ""
        typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2))
        typeText(text)
        XCTAssertEqual(value as? String, text, "pole nie zostało poprawnie wyczyszczone", file: file, line: line)
    }

    var hasFocus: Bool { (value(forKey: "hasKeyboardFocus") as? Bool) ?? false }

    func typeInto(_ text: String) {
        tap()
        typeText(text)
    }

    /// Pole hasła: przy szybkim wpisywaniu telefon potrafi zgubić znaki, więc wpisujemy po jednym
    /// i sprawdzamy liczbę kropek; w razie różnicy czyścimy i próbujemy ponownie.
    func typeSecure(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        var values: [String] = []
        for _ in 0..<3 {
            tap()
            if !hasFocus { sleep(1); tap() }
            let current = (value as? String) ?? ""
            if !current.isEmpty {
                typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2))
            }
            for ch in text { typeText(String(ch)) }
            if ((value as? String) ?? "").count == text.count { return }
            values.append((value as? String) ?? "nil")
        }
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.lifetime = .keepAlways
        XCTContext.runActivity(named: "diag") { $0.add(shot); $0.add(XCTAttachment(string: XCUIApplication().debugDescription)) }
        XCTFail("nie udało się wpisać hasła, wartości: \(values)", file: file, line: line)
    }
}
