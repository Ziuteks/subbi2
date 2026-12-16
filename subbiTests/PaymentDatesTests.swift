import Foundation
import Testing
@testable import subbi

/// Funkcja 1: `Payment.dates(from:to:)` – daty płatności jednego okresu w przedziale [od, do).
@Suite("Jednostkowe: Payment.dates(from:to:)")
struct PaymentDatesTests {
    @Test("Płatności miesięczne w tym samym dniu miesiąca i o tej samej godzinie")
    func monthly() {
        let p = Payment(startDate: date(2026, 1, 15), price: 10, period: .month)
        #expect(p.dates(from: date(2026, 1, 1, 0), to: date(2026, 5, 1, 0))
                == [date(2026, 1, 15), date(2026, 2, 15), date(2026, 3, 15), date(2026, 4, 15)])
    }

    @Test("Koniec miesiąca: 31 stycznia → 28 lutego → 31 marca → 30 kwietnia (liczone zawsze od daty startu)")
    func endOfMonth() {
        let p = Payment(startDate: date(2026, 1, 31), price: 10, period: .month)
        #expect(p.dates(from: date(2026, 1, 1, 0), to: date(2026, 5, 1, 0))
                == [date(2026, 1, 31), date(2026, 2, 28), date(2026, 3, 31), date(2026, 4, 30)])
    }

    @Test("Płatności roczne od 29 lutego: 28 lutego w latach zwykłych, 29 w przestępnych")
    func yearlyLeapDay() {
        let p = Payment(startDate: date(2024, 2, 29), price: 100, period: .year)
        #expect(p.dates(from: date(2024, 1, 1, 0), to: date(2029, 1, 1, 0))
                == [date(2024, 2, 29), date(2025, 2, 28), date(2026, 2, 28), date(2027, 2, 28), date(2028, 2, 29)])
    }

    @Test("Koniec okresu (endDate) nie należy do okresu – płatność w tej chwili już się nie liczy")
    func endDateIsExclusive() {
        let p = Payment(startDate: date(2026, 1, 10), endDate: date(2026, 3, 10), price: 10, period: .month)
        #expect(p.dates(from: date(2026, 1, 1, 0), to: date(2026, 12, 1, 0)) == [date(2026, 1, 10), date(2026, 2, 10)])
    }

    @Test("Granice przedziału: początek wliczony, koniec nie")
    func rangeBounds() {
        let p = Payment(startDate: date(2026, 1, 10), price: 10, period: .month)
        #expect(p.dates(from: date(2026, 2, 10), to: date(2026, 3, 10)) == [date(2026, 2, 10)])
    }

    @Test("Przedział przed pierwszą płatnością albo pusty okres – brak płatności")
    func emptyResults() {
        let p = Payment(startDate: date(2026, 6, 1), price: 10, period: .month)
        #expect(p.dates(from: date(2026, 1, 1), to: date(2026, 6, 1)).isEmpty)
        let empty = Payment(startDate: date(2026, 3, 5), endDate: date(2026, 3, 5), price: 10, period: .month)
        #expect(empty.dates(from: date(2026, 1, 1), to: date(2027, 1, 1)).isEmpty)
    }
}
