import Foundation
import Testing
@testable import subbi

/// Funkcja 3: `Subscription.deactivate(now:)` – koniec płatności od chwili dezaktywacji.
@Suite("Jednostkowe: Subscription.deactivate(now:)")
struct DeactivateTests {
    private func dates(_ s: Subscription) -> [Date] {
        s.charges(from: date(2026, 1, 1, 0), to: date(2027, 1, 1, 0)).map(\.date)
    }

    @Test("Dezaktywacja: płatności do tej chwili zostają, kolejnych nie ma")
    func deactivate() {
        var s = makeSub(first: date(2026, 1, 15))
        s.deactivate(now: date(2026, 3, 20))
        #expect(!s.isActive)
        #expect(s.deactivatedAt == date(2026, 3, 20))
        #expect(dates(s) == [date(2026, 1, 15), date(2026, 2, 15), date(2026, 3, 15)])
    }

    @Test("Zaplanowana zmiana ceny, która jeszcze się nie zaczęła, przepada")
    func dropsScheduledChange() {
        var s = makeSub(price: 10, first: date(2026, 1, 15))
        s.changePlan(price: 20, period: .month, now: date(2026, 3, 20))
        s.deactivate(now: date(2026, 3, 25))
        #expect(s.payments == [Payment(startDate: date(2026, 1, 15), endDate: date(2026, 3, 25), price: 10, period: .month)])
    }

    @Test("Subskrypcja bez żadnej płatności (pierwsza w przyszłości) zostaje pustym okresem")
    func beforeFirstPayment() {
        var s = makeSub(first: date(2026, 4, 1))
        s.deactivate(now: date(2026, 3, 20))
        #expect(s.payments == [Payment(startDate: date(2026, 3, 20), endDate: date(2026, 3, 20), price: 10, period: .month)])
        #expect(dates(s).isEmpty)
    }

    @Test("Ponowna dezaktywacja nieaktywnej niczego nie zmienia")
    func alreadyInactive() {
        var s = makeSub(first: date(2026, 1, 15))
        s.deactivate(now: date(2026, 3, 20))
        let before = s.payments
        s.deactivate(now: date(2026, 5, 1))
        #expect(s.payments == before)
    }

    @Test("Dezaktywacja przed startem zaplanowanej aktywacji: aktywacja przepada, data dezaktywacji zostaje pierwotna")
    func cancelsFutureReactivation() {
        var s = makeSub(first: date(2026, 1, 15))
        s.deactivate(now: date(2026, 3, 20))
        s.reactivate(firstPayment: date(2026, 5, 1))
        #expect(s.isActive)
        s.deactivate(now: date(2026, 4, 10))
        #expect(s.payments.count == 1)
        #expect(s.deactivatedAt == date(2026, 3, 20))
    }
}
