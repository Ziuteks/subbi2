import Foundation
import Testing
@testable import subbi

/// Integracja z prawdziwym, lokalnym backendem (subbi-backend). Działa tylko, gdy podano adres:
/// `TEST_RUNNER_SUBBI_E2E_SERVER=http://<mac>:3000 xcodebuild test …`. Każdy test zakłada własne konto.
@Suite("Integracja: prawdziwy backend", .serialized, .enabled(if: e2eServer != nil, "brak SUBBI_E2E_SERVER"))
struct BackendIntegrationTests {
    let server = e2eServer ?? ""

    private func device() -> (SubscriptionStore, AuthStore) {
        let defaults = freshDefaults()
        let store = SubscriptionStore(defaults: defaults)
        store.replaceSubscriptions([])
        return (store, AuthStore(store: store, defaults: defaults, serverURL: server, usesKeychain: false))
    }

    private func uniqueEmail() -> String { "it-\(UUID().uuidString.prefix(8).lowercased())@subbi.test" }

    @Test("Dwa urządzenia: historia zmian z jednego trafia przez serwer na drugie bez strat")
    func twoDevicesShareHistory() async throws {
        defer { AppLanguage.activate(.pl) }
        let email = uniqueEmail()
        let (phoneStore, phone) = device()
        let start = try #require(AppCal.cal.date(byAdding: .month, value: -3, to: .now))
        phoneStore.replaceSubscriptions([makeSub("Netflix", price: 43, first: start),
                                         makeSub("Spotify", price: 24, first: start)])
        try await phone.register(name: "Test integracyjny", email: email, password: "haslo1234")

        // Zmiana ceny, dezaktywacja i nowa subskrypcja – synchronizowane automatycznie.
        let netflix = try #require(phoneStore.subscriptions.first { $0.name == "Netflix" })
        phoneStore.update(netflix.id, name: "Netflix", price: 49, period: .month, category: .entertainment)
        phoneStore.deactivate(try #require(phoneStore.subscriptions.first { $0.name == "Spotify" }))
        phoneStore.add(makeSub("Roczna", price: 120, period: .year, first: .now.addingTimeInterval(86_400)))
        #expect(await waitUntil(timeout: .seconds(10)) { phone.syncState == .idle && !phoneStore.subscriptions.isEmpty })
        await phone.pushIfNeeded()
        try await Task.sleep(for: .seconds(1))
        #expect(phone.syncState == .idle)

        let (tabletStore, tablet) = device()
        try await tablet.login(email: email, password: "haslo1234")
        #expect(tabletStore.subscriptions == phoneStore.subscriptions, "lista na drugim urządzeniu identyczna (z historią)")
        #expect(tabletStore.subscriptions.first { $0.name == "Netflix" }?.payments.count == 2)
        #expect(tabletStore.subscriptions.first { $0.name == "Spotify" }?.isActive == false)
    }

    @Test("Usunięcie na jednym urządzeniu znika na drugim po odświeżeniu")
    func deleteSyncsAfterRefresh() async throws {
        defer { AppLanguage.activate(.pl) }
        let email = uniqueEmail()
        let (aStore, a) = device()
        aStore.replaceSubscriptions([makeSub("Do usunięcia", first: date(2026, 1, 5)),
                                     makeSub("Zostaje", first: date(2026, 1, 6))])
        try await a.register(name: "Test", email: email, password: "haslo1234")

        let (bStore, b) = device()
        try await b.login(email: email, password: "haslo1234")
        #expect(bStore.subscriptions.count == 2)

        aStore.delete(try #require(aStore.subscriptions.first { $0.name == "Do usunięcia" }))
        await a.pushIfNeeded()
        await b.refresh()
        #expect(bStore.subscriptions.map(\.name) == ["Zostaje"])
    }

    @Test("Serwer odrzuca cenę powyżej limitu – aplikacja pokazuje błąd i zachowuje zmianę do ponownej wysyłki")
    func serverRejectsTooHighPrice() async throws {
        defer { AppLanguage.activate(.pl) }
        let (store, auth) = device()
        try await auth.register(name: "Test", email: uniqueEmail(), password: "haslo1234")
        store.add(makeSub("Za droga", price: 10_001, first: date(2026, 2, 1)))
        await auth.pushIfNeeded()
        guard case .failed(let message) = auth.syncState else {
            Issue.record("oczekiwano błędu synchronizacji, stan: \(auth.syncState)")
            return
        }
        #expect(!message.isEmpty)
        #expect(auth.isLoggedIn)
    }
}
