import Foundation
@testable import subbi

/// Data w kalendarzu aplikacji (z godziną płatności).
func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9, _ min: Int = 0) -> Date {
    AppCal.cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}

func makeSub(_ name: String = "Test", price: Double = 10, period: BillingPeriod = .month,
             first: Date, category: SubCategory = .entertainment) -> Subscription {
    Subscription(name: name, price: price, period: period, firstPayment: first,
                 category: category, symbol: "creditcard.fill", colorHex: 0x5E6AD2)
}

/// Pusty, osobny zestaw UserDefaults dla jednego testu: polski, bez przypomnień i dźwięków.
func freshDefaults(reminders: Bool = false) -> UserDefaults {
    let name = "subbi.tests.\(UUID().uuidString)"
    let d = UserDefaults(suiteName: name)!
    d.removePersistentDomain(forName: name)
    d.set("pl", forKey: "language")
    d.set(reminders, forKey: "remindersEnabled")
    d.set(false, forKey: "soundsEnabled")
    return d
}

/// Adres lokalnego backendu dla testów z prawdziwym serwerem
/// (`TEST_RUNNER_SUBBI_E2E_SERVER=http://…:3000` przy `xcodebuild test`).
var e2eServer: String? {
    ProcessInfo.processInfo.environment["SUBBI_E2E_SERVER"].flatMap { $0.isEmpty ? nil : $0 }
}

/// Czeka (bez blokowania wątku głównego), aż warunek będzie spełniony.
@discardableResult
func waitUntil(timeout: Duration = .seconds(5), _ condition: () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now + timeout
    while !condition() {
        if clock.now > deadline { return false }
        try? await Task.sleep(for: .milliseconds(50))
    }
    return true
}
