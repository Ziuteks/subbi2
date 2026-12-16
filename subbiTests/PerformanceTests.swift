import XCTest
@testable import subbi

/// Proste testy wydajności (XCTest `measure`, 5 powtórzeń) na dużych, ale realistycznych danych.
final class PerformanceTests: XCTestCase {
    /// 200 subskrypcji, każda z 3-letnią historią i 3 zmianami ceny.
    @MainActor private func bigList(count: Int = 200) -> [Subscription] {
        let start = AppCal.cal.date(byAdding: .year, value: -3, to: .now)!
        return (0..<count).map { i in
            var s = makeSub("Usługa \(i)", price: Double(10 + i % 50),
                            period: i % 5 == 0 ? .year : .month,
                            first: start.addingTimeInterval(Double(i) * 3600))
            for k in 1...3 {
                s.changePlan(price: s.price + 1, period: s.period,
                             now: AppCal.cal.date(byAdding: .month, value: k * 9, to: start)!)
            }
            return s
        }
    }

    /// Statystyki (wykres 6 miesięcy, kalendarz bieżącego miesiąca, sumy, najbliższe płatności).
    @MainActor
    func testStatisticsComputation() {
        let store = SubscriptionStore(defaults: freshDefaults())
        store.replaceSubscriptions(bigList())
        measure(metrics: [XCTClockMetric()]) {
            _ = store.monthTotals(last: 6)
            _ = store.payments(inMonthOf: .now)
            _ = store.monthlyTotal + store.yearlyTotal
            _ = store.upcoming
        }
    }

    /// Zapis i odczyt listy w formacie API/UserDefaults (JSON z historią) – 1000 subskrypcji.
    @MainActor
    func testJSONRoundTrip() throws {
        let list = bigList(count: 1000)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            let data = try! encoder.encode(list)
            let back = try! decoder.decode([Subscription].self, from: data)
            XCTAssertEqual(back.count, list.count)
        }
    }
}
