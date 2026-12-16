import Foundation
import Testing
@testable import subbi

/// Funkcja 4: `Subscription.nextPayment(after:)` – najbliższa płatność (ekran główny, lista „najbliższe płatności”).
@Suite("Jednostkowe: Subscription.nextPayment(after:)")
struct NextPaymentTests {
    @Test("Aktywna miesięczna: najbliższa płatność w kolejnym miesiącu")
    func nextMonth() {
        let s = makeSub(first: date(2026, 1, 15))
        #expect(s.nextPayment(after: date(2026, 3, 20, 12)) == date(2026, 4, 15))
    }

    @Test("Płatność dziś, jeszcze przed godziną płatności: to ona jest najbliższa")
    func laterToday() {
        let s = makeSub(first: date(2026, 1, 15))
        #expect(s.nextPayment(after: date(2026, 3, 15, 8)) == date(2026, 3, 15))
    }

    @Test("Roczna: najbliższa rocznica")
    func yearly() {
        let s = makeSub(price: 120, period: .year, first: date(2025, 6, 1))
        #expect(s.nextPayment(after: date(2026, 3, 1)) == date(2026, 6, 1))
    }

    @Test("Nieaktywna nie ma najbliższej płatności")
    func inactive() {
        var s = makeSub(first: date(2026, 1, 15))
        s.deactivate(now: date(2026, 3, 20))
        #expect(s.nextPayment(after: date(2026, 3, 25)) == nil)
    }

    @Test("Po ponownej aktywacji: pierwsza płatność nowego okresu")
    func afterReactivation() {
        var s = makeSub(first: date(2026, 1, 15))
        s.deactivate(now: date(2026, 3, 20))
        s.reactivate(firstPayment: date(2026, 5, 1))
        #expect(s.nextPayment(after: date(2026, 3, 25)) == date(2026, 5, 1))
    }

    @Test("Aktywacja w dniu, w którym była już płatność: najbliższa jest pierwsza z nowego okresu")
    func reactivationOnPaymentDay() {
        var s = makeSub(first: date(2026, 1, 15))
        s.deactivate(now: date(2026, 3, 15, 10))         // po płatności 15.03 o 9:00
        s.reactivate(firstPayment: date(2026, 3, 25))
        let next = s.nextPayment(after: date(2026, 3, 15, 11))
        #expect(next == date(2026, 3, 25), "otrzymano: \(String(describing: next))")
    }
}
