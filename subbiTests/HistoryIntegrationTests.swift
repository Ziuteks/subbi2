import Foundation
import Testing
@testable import subbi

/// Integracja: historia płatności (`Subscription`) + magazyn (`SubscriptionStore`) + zapis w UserDefaults
/// + dane dla kalendarza i wykresów. Operacje wykonywane tak jak z interfejsu – przez metody magazynu.
@Suite("Integracja: historia płatności, magazyn i statystyki")
struct HistoryIntegrationTests {
    private func store(with subs: [Subscription], defaults: UserDefaults = freshDefaults()) -> SubscriptionStore {
        let store = SubscriptionStore(defaults: defaults)
        store.replaceSubscriptions(subs)
        return store
    }

    @Test("Zmiana ceny: kalendarz i wykres pokazują starą cenę wstecz i nową od najbliższej płatności")
    func priceChangeFlowsToCalendarAndChart() throws {
        let now = Date.now
        // Płatności co miesiąc, najbliższa za 2 dni (żadna nie wypada dziś).
        let first = try #require(AppCal.cal.date(byAdding: .month, value: -3, to: now.addingTimeInterval(2 * 86_400)))
        let sub = makeSub("Netflix", price: 20, first: first)
        let store = store(with: [sub])

        store.update(sub.id, name: "Netflix", price: 35, period: .month, category: .entertainment)
        let edited = try #require(store.subscriptions.first)
        let next = try #require(edited.nextPayment())

        // Kalendarz: miesiąc najbliższej płatności – nowa cena; 2 miesiące wcześniej – stara.
        #expect(store.payments(inMonthOf: next).map(\.price) == [35])
        let past = try #require(AppCal.cal.date(byAdding: .month, value: -2, to: next))
        #expect(store.payments(inMonthOf: past).map(\.price) == [20])
        // Wykres 6 miesięcy: same 20 (zmiana zaczyna się dopiero w przyszłości lub w tym miesiącu).
        let totals = store.monthTotals(last: 6)
        #expect(totals.dropLast().allSatisfy { $0.amount == 0 || $0.amount == 20 })
        // Sumy na ekranie głównym liczą bieżącą cenę.
        #expect(store.monthlyTotal == 35)
    }

    @Test("Dezaktywacja i aktywacja: płatności znikają z przyszłości, zostają w przeszłości i wracają od nowej daty")
    func deactivateReactivateFlow() throws {
        let now = Date.now
        let first = try #require(AppCal.cal.date(byAdding: .month, value: -4, to: now.addingTimeInterval(2 * 86_400)))
        let sub = makeSub("Spotify", price: 12, first: first)
        let store = store(with: [sub])

        store.deactivate(sub)
        #expect(store.monthlyTotal == 0)
        #expect(store.upcoming.isEmpty)
        let lastMonth = try #require(AppCal.cal.date(byAdding: .month, value: -2, to: now))
        #expect(store.payments(inMonthOf: lastMonth).map(\.price) == [12], "historia sprzed dezaktywacji zostaje")
        let nextMonth = try #require(AppCal.cal.date(byAdding: .month, value: 2, to: now))
        #expect(store.payments(inMonthOf: nextMonth).isEmpty)

        let restart = try #require(AppCal.cal.date(byAdding: .day, value: 10, to: now))
        store.reactivate(try #require(store.subscriptions.first), firstPayment: restart)
        let active = try #require(store.subscriptions.first)
        #expect(active.isActive)
        #expect(active.payments.count == 2)
        #expect(store.upcoming.first?.date == restart)
        #expect(store.monthlyTotal == 12)
    }

    @Test("Aktywacja w dniu, w którym była już płatność: najbliższa płatność to pierwsza z nowego okresu")
    func reactivationOnPaymentDay() throws {
        let now = Date.now
        // Płatność dziś godzinę temu, potem dezaktywacja i aktywacja od daty za 10 dni.
        let first = try #require(AppCal.cal.date(byAdding: .month, value: -4, to: now.addingTimeInterval(-3600)))
        try #require(AppCal.cal.isDateInToday(now.addingTimeInterval(-3600)), "test wymaga, by od północy minęła godzina")
        let sub = makeSub("Spotify", price: 12, first: first)
        let store = store(with: [sub])
        store.deactivate(sub)
        let restart = try #require(AppCal.cal.date(byAdding: .day, value: 10, to: now))
        store.reactivate(try #require(store.subscriptions.first), firstPayment: restart)

        #expect(store.upcoming.first?.date == restart,
                "najbliższa płatność: \(String(describing: store.upcoming.first?.date)), oczekiwano \(restart)")
    }

    @Test("Historia przetrwa ponowne uruchomienie aplikacji (zapis w UserDefaults)")
    func historySurvivesRelaunch() throws {
        let defaults = freshDefaults()
        let first = try #require(AppCal.cal.date(byAdding: .month, value: -5, to: .now))
        let a = makeSub("A", price: 10, first: first)
        let b = makeSub("B", price: 99, period: .year, first: first)
        let store = store(with: [a, b], defaults: defaults)
        store.update(a.id, name: "A", price: 15, period: .month, category: .tools)
        store.deactivate(b)
        store.currency = "EUR"

        let relaunched = SubscriptionStore(defaults: defaults)
        #expect(relaunched.subscriptions == store.subscriptions)
        #expect(relaunched.subscriptions[0].payments.count == 2)
        #expect(relaunched.subscriptions[0].category == .tools)
        #expect(relaunched.inactiveSubscriptions.map(\.name) == ["B"])
        #expect(relaunched.currency == "EUR")
        #expect(relaunched.money(15).contains("€"))
    }

    @Test("Okres roczny → miesięczny: koszt miesięczny i płatności w kalendarzu")
    func yearlyToMonthly() throws {
        let first = try #require(AppCal.cal.date(byAdding: .month, value: -2, to: .now))
        let sub = makeSub("Disney+", price: 240, period: .year, first: first)
        let store = store(with: [sub])
        #expect(store.monthlyTotal == 20)

        store.update(sub.id, name: "Disney+", price: 30, period: .month, category: .entertainment)
        let edited = try #require(store.subscriptions.first)
        #expect(edited.period == .month && store.monthlyTotal == 30)
        // Nowy okres zaczyna się w rocznicy (najbliższa płatność roczna), wcześniej nie ma płatności miesięcznych.
        let change = try #require(edited.payments.last?.startDate)
        #expect(change > .now)
        let beforeChange = try #require(AppCal.cal.date(byAdding: .month, value: -1, to: change))
        #expect(store.payments(inMonthOf: beforeChange).filter { $0.date > .now }.isEmpty)
    }

    @Test("Zmiana języka: kwoty i daty w nowym języku, wybór zapisany")
    func languageSwitch() {
        let defaults = freshDefaults()
        let store = SubscriptionStore(defaults: defaults)
        #expect(store.dayText(.now) == "Dziś")
        store.language = .en
        defer { AppLanguage.activate(.pl) }
        #expect(store.dayText(.now) == "Today")
        #expect(store.money(22.99).contains("22.99"))
        #expect(AppLanguage.saved(in: defaults) == .en)
    }
}
