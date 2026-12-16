import Foundation
import Testing
@testable import subbi

/// Integracja: `AuthStore` + `APIClient` + `SubscriptionStore` z podstawionym serwerem (`StubURLProtocol`).
/// Sprawdza zasady synchronizacji opisane w AuthStore: logowanie, wysyłanie zmian, odświeżanie, 401, wylogowanie.
@Suite("Integracja: logowanie i synchronizacja (podstawiony serwer)", .serialized)
struct SyncIntegrationTests {
    let server = "https://stub.test"
    let sessionJSON = #"{"token":"tok-1","user":{"id":"u1","email":"ala@test.pl","name":"Ala"}}"#
    let meJSON = #"{"id":"u1","email":"ala@test.pl","name":"Ala"}"#

    init() { StubURLProtocol.install() }

    private func makeAuth(_ subs: [Subscription]) -> (SubscriptionStore, AuthStore, UserDefaults) {
        let defaults = freshDefaults()
        let store = SubscriptionStore(defaults: defaults)
        store.replaceSubscriptions(subs)
        let auth = AuthStore(store: store, defaults: defaults, serverURL: server, usesKeychain: false)
        return (store, auth, defaults)
    }

    private func json(_ subs: [Subscription]) throws -> String {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return String(decoding: try e.encode(subs), as: UTF8.self)
    }

    private func decodeBody(_ data: Data) throws -> [Subscription] {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try d.decode([Subscription].self, from: data)
    }

    @Test("Logowanie na konto z danymi: lista z serwera zastępuje lokalną, nic nie jest wysyłane")
    func loginReplacesLocalList() async throws {
        let local = [makeSub("Lokalna", first: date(2026, 1, 1))]
        var remoteSub = makeSub("Z serwera", price: 20, first: date(2025, 6, 1))
        remoteSub.changePlan(price: 25, period: .month, now: date(2026, 2, 10))
        let (store, auth, _) = makeAuth(local)
        StubURLProtocol.on("POST /auth/login", .json(200, sessionJSON))
        StubURLProtocol.on("GET /subscriptions", .json(200, try json([remoteSub])))

        try await auth.login(email: "ala@test.pl", password: "haslo1234")

        #expect(auth.isLoggedIn && auth.user?.name == "Ala")
        #expect(store.subscriptions == [remoteSub], "historia z serwera zachowana 1:1")
        #expect(StubURLProtocol.requests("PUT /subscriptions").isEmpty)
        #expect(StubURLProtocol.requests("GET /subscriptions").first?.authorization == "Bearer tok-1")
    }

    @Test("Rejestracja (puste konto): lokalna lista trafia na serwer")
    func registerUploadsLocalList() async throws {
        let local = [makeSub("A", first: date(2026, 1, 1)), makeSub("B", price: 99, period: .year, first: date(2026, 2, 1))]
        let (store, auth, _) = makeAuth(local)
        StubURLProtocol.on("POST /auth/register", .json(201, sessionJSON))
        StubURLProtocol.on("GET /subscriptions", .json(200, "[]"))
        StubURLProtocol.on("PUT /subscriptions", .echo)

        defer { AppLanguage.activate(.pl) } // rejestracja ustawia język systemu
        try await auth.register(name: "Ala", email: "ala@test.pl", password: "haslo1234")

        let put = try #require(StubURLProtocol.requests("PUT /subscriptions").first)
        #expect(try decodeBody(put.body) == local)
        #expect(store.subscriptions == local)
        #expect(auth.isLoggedIn)
    }

    @Test("Zmiana w aplikacji: po krótkim opóźnieniu wysyłana jest cała lista (jedno żądanie na serię zmian)")
    func localChangesArePushedDebounced() async throws {
        let (store, auth, defaults) = makeAuth([])
        StubURLProtocol.on("POST /auth/login", .json(200, sessionJSON))
        StubURLProtocol.on("GET /subscriptions", .json(200, try json([makeSub("X", first: date(2026, 1, 1))])))
        StubURLProtocol.on("PUT /subscriptions", .echo)
        try await auth.login(email: "ala@test.pl", password: "haslo1234")

        store.add(makeSub("Nowa 1", first: date(2026, 3, 1)))
        store.add(makeSub("Nowa 2", first: date(2026, 3, 2)))
        #expect(defaults.bool(forKey: "sync.dirty"), "zmiana oznaczona do wysłania")

        let sent = await waitUntil { !StubURLProtocol.requests("PUT /subscriptions").isEmpty && auth.syncState == .idle }
        #expect(sent)
        try await Task.sleep(for: .milliseconds(800))
        let puts = StubURLProtocol.requests("PUT /subscriptions")
        #expect(puts.count == 1, "dwie szybkie zmiany = jedno wysłanie")
        #expect(try decodeBody(try #require(puts.last).body).map(\.name) == ["X", "Nowa 1", "Nowa 2"])
        #expect(defaults.bool(forKey: "sync.dirty") == false)
    }

    @Test("Błąd sieci przy wysyłaniu: zmiany czekają, a odświeżenie ich nie nadpisuje")
    func failedPushKeepsLocalChanges() async throws {
        let (store, auth, defaults) = makeAuth([])
        StubURLProtocol.on("POST /auth/login", .json(200, sessionJSON))
        StubURLProtocol.on("GET /subscriptions", .json(200, try json([makeSub("X", first: date(2026, 1, 1))])))
        try await auth.login(email: "ala@test.pl", password: "haslo1234")

        StubURLProtocol.on("PUT /subscriptions", .failure(.notConnectedToInternet))
        store.add(makeSub("Offline", first: date(2026, 3, 1)))
        #expect(await waitUntil { if case .failed = auth.syncState { true } else { false } })
        #expect(defaults.bool(forKey: "sync.dirty"))

        await auth.refresh() // powrót do aplikacji, nadal bez sieci
        #expect(store.subscriptions.map(\.name) == ["X", "Offline"], "lokalna zmiana nie została nadpisana")

        // Sieć wraca: odświeżenie najpierw wysyła zmiany.
        StubURLProtocol.on("PUT /subscriptions", .echo)
        StubURLProtocol.on("GET /me", .json(200, meJSON))
        StubURLProtocol.on("GET /subscriptions", .json(200, try json(store.subscriptions)))
        await auth.refresh()
        #expect(auth.syncState == .idle)
        #expect(defaults.bool(forKey: "sync.dirty") == false)
        #expect(store.subscriptions.map(\.name) == ["X", "Offline"])
    }

    @Test("Odświeżenie pobiera zmiany z innego urządzenia")
    func refreshPullsRemoteChanges() async throws {
        let (store, auth, _) = makeAuth([])
        StubURLProtocol.on("POST /auth/login", .json(200, sessionJSON))
        StubURLProtocol.on("GET /subscriptions", .json(200, try json([makeSub("X", first: date(2026, 1, 1))])))
        try await auth.login(email: "ala@test.pl", password: "haslo1234")

        var changed = makeSub("Inne urządzenie", first: date(2026, 2, 1))
        changed.deactivate(now: date(2026, 5, 1))
        StubURLProtocol.on("GET /me", .json(200, #"{"id":"u1","email":"ala@test.pl","name":"Ala Nowak"}"#))
        StubURLProtocol.on("GET /subscriptions", .json(200, try json([changed])))
        await auth.refresh()

        #expect(store.subscriptions == [changed])
        #expect(auth.user?.name == "Ala Nowak")
        #expect(StubURLProtocol.requests("PUT /subscriptions").isEmpty, "pobranie danych nie odsyła ich z powrotem")
    }

    @Test("401 przy odświeżeniu kończy sesję, czyści dane i pokazuje komunikat")
    func unauthorizedEndsSession() async throws {
        let (store, auth, _) = makeAuth([])
        StubURLProtocol.on("POST /auth/login", .json(200, sessionJSON))
        StubURLProtocol.on("GET /subscriptions", .json(200, try json([makeSub("X", first: date(2026, 1, 1))])))
        try await auth.login(email: "ala@test.pl", password: "haslo1234")

        StubURLProtocol.on("GET /me", .json(401, #"{"error":"Nieprawidłowy token."}"#))
        StubURLProtocol.on("GET /subscriptions", .json(401, #"{"error":"Nieprawidłowy token."}"#))
        await auth.refresh()

        #expect(!auth.isLoggedIn)
        #expect(store.subscriptions.isEmpty)
        #expect(auth.notice == "Sesja wygasła. Zaloguj się ponownie.")
    }

    @Test("Wylogowanie najpierw wysyła niezsynchronizowane zmiany, potem czyści urządzenie")
    func logoutFlushesPendingChanges() async throws {
        let (store, auth, _) = makeAuth([])
        StubURLProtocol.on("POST /auth/login", .json(200, sessionJSON))
        StubURLProtocol.on("GET /subscriptions", .json(200, try json([makeSub("X", first: date(2026, 1, 1))])))
        StubURLProtocol.on("PUT /subscriptions", .echo)
        try await auth.login(email: "ala@test.pl", password: "haslo1234")

        store.add(makeSub("Ostatnia zmiana", first: date(2026, 4, 1)))
        await auth.logout() // przed upływem opóźnienia wysyłki

        let put = try #require(StubURLProtocol.requests("PUT /subscriptions").last)
        #expect(try decodeBody(put.body).map(\.name) == ["X", "Ostatnia zmiana"])
        #expect(!auth.isLoggedIn && store.subscriptions.isEmpty)
    }

    @Test("Błędne hasło: komunikat serwera, brak sesji, lokalne dane nietknięte")
    func wrongPassword() async throws {
        let local = [makeSub("Lokalna", first: date(2026, 1, 1))]
        let (store, auth, _) = makeAuth(local)
        StubURLProtocol.on("POST /auth/login", .json(401, #"{"error":"Nieprawidłowy e-mail lub hasło."}"#))

        let error = await #expect(throws: APIError.self) {
            try await auth.login(email: "ala@test.pl", password: "zle")
        }
        #expect(error?.message == "Nieprawidłowy e-mail lub hasło.")
        #expect(!auth.isLoggedIn)
        #expect(store.subscriptions == local)
    }
}
