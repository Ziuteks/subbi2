import Foundation
import Testing
@testable import subbi

/// Funkcja 2: `Subscription.changePlan(price:period:now:)` – nowa cena/okres od najbliższej płatności.
@Suite("Jednostkowe: Subscription.changePlan(price:period:now:)")
struct ChangePlanTests {
    private func prices(_ s: Subscription) -> [Double] {
        s.charges(from: date(2026, 1, 1, 0), to: date(2026, 7, 1, 0)).map(\.price)
    }

    @Test("Zmiana ceny w trakcie okresu: wcześniejsze płatności po starej cenie, od najbliższej – nowa")
    func priceChange() {
        var s = makeSub(price: 10, first: date(2026, 1, 15))
        s.changePlan(price: 20, period: .month, now: date(2026, 3, 20))
        #expect(s.payments == [
            Payment(startDate: date(2026, 1, 15), endDate: date(2026, 4, 15), price: 10, period: .month),
            Payment(startDate: date(2026, 4, 15), price: 20, period: .month),
        ])
        #expect(prices(s) == [10, 10, 10, 20, 20, 20])
        #expect(s.price == 20 && s.isActive)
    }

    @Test("Zmiana w chwili płatności: ta płatność jeszcze po starej cenie")
    func changeAtPaymentMoment() {
        var s = makeSub(price: 10, first: date(2026, 1, 15))
        s.changePlan(price: 20, period: .month, now: date(2026, 3, 15))
        #expect(s.payments.last?.startDate == date(2026, 4, 15))
        #expect(prices(s) == [10, 10, 10, 20, 20, 20])
    }

    @Test("Zmiana okresu z miesięcznego na roczny od najbliższej płatności")
    func periodChange() {
        var s = makeSub(price: 10, first: date(2026, 1, 15))
        s.changePlan(price: 100, period: .year, now: date(2026, 3, 20))
        #expect(s.period == .year && s.price == 100)
        #expect(s.charges(from: date(2026, 1, 1, 0), to: date(2028, 1, 1, 0)).map(\.date)
                == [date(2026, 1, 15), date(2026, 2, 15), date(2026, 3, 15), date(2026, 4, 15), date(2027, 4, 15)])
    }

    @Test("Druga zmiana przed startem nowej ceny poprawia zaplanowany okres zamiast dodawać kolejny")
    func secondChangeBeforeStart() {
        var s = makeSub(price: 10, first: date(2026, 1, 15))
        s.changePlan(price: 20, period: .month, now: date(2026, 3, 20))
        s.changePlan(price: 30, period: .month, now: date(2026, 3, 25))
        #expect(s.payments.count == 2)
        #expect(s.payments.last == Payment(startDate: date(2026, 4, 15), price: 30, period: .month))
    }

    @Test("Powrót do starej ceny przed startem zmiany scala historię z powrotem w jeden okres")
    func revertMerges() {
        var s = makeSub(price: 10, first: date(2026, 1, 15))
        s.changePlan(price: 20, period: .month, now: date(2026, 3, 20))
        s.changePlan(price: 10, period: .month, now: date(2026, 3, 25))
        #expect(s.payments == [Payment(startDate: date(2026, 1, 15), price: 10, period: .month)])
    }

    @Test("Bez zmian ceny i okresu albo dla nieaktywnej – historia się nie zmienia")
    func noOp() {
        var s = makeSub(price: 10, first: date(2026, 1, 15))
        let before = s.payments
        s.changePlan(price: 10, period: .month, now: date(2026, 3, 20))
        #expect(s.payments == before)

        s.deactivate(now: date(2026, 3, 20))
        let inactive = s.payments
        s.changePlan(price: 50, period: .month, now: date(2026, 4, 1))
        #expect(s.payments == inactive)
    }
}
