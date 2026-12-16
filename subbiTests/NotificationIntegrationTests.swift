import Foundation
import Testing
import UserNotifications
@testable import subbi

/// Integracja: magazyn + `NotificationManager` + systemowe `UNUserNotificationCenter` na telefonie.
/// Wymaga zgody na powiadomienia dla aplikacji subbi (jeśli jej nie ma, test zgłasza to jako problem).
/// Uwaga: czyści zaplanowane przypomnienia Subbi – wrócą przy zwykłym uruchomieniu aplikacji.
@Suite("Integracja: przypomnienia w systemie", .serialized)
struct NotificationIntegrationTests {
    let center = UNUserNotificationCenter.current()

    private func pending() async -> [UNNotificationRequest] {
        try? await Task.sleep(for: .milliseconds(500)) // `add` działa asynchronicznie
        return await center.pendingNotificationRequests()
    }

    @Test("Włączone przypomnienia: po 1 powiadomieniu na płatność, dokładnie N godzin wcześniej, z ceną")
    func remindersAreScheduled() async throws {
        let settings = await center.notificationSettings()
        try #require(settings.authorizationStatus == .authorized, "brak zgody na powiadomienia dla subbi")
        defer { center.removeAllPendingNotificationRequests() }

        let payment = Date.now.addingTimeInterval(3 * 86_400).rounded()
        let store = SubscriptionStore(defaults: freshDefaults(reminders: true))
        store.reminderHours = 24
        store.replaceSubscriptions([makeSub("Netflix", price: 43, first: payment)])

        let requests = await pending()
        #expect(requests.count == 3, "3 najbliższe płatności (120 dni)")
        let first = try #require(requests.compactMap { r -> (UNNotificationRequest, Date)? in
            guard let t = r.trigger as? UNCalendarNotificationTrigger, let d = t.nextTriggerDate() else { return nil }
            return (r, d)
        }.min { $0.1 < $1.1 })
        #expect(abs(first.1.timeIntervalSince(payment.addingTimeInterval(-24 * 3600))) < 1)
        #expect(first.0.content.body.contains("Netflix"))
        #expect(first.0.content.body.contains("43"))
    }

    @Test("Zmiana ustawienia godzin, dezaktywacja i wyłączenie przypomnień aktualizują system")
    func remindersFollowChanges() async throws {
        let settings = await center.notificationSettings()
        try #require(settings.authorizationStatus == .authorized, "brak zgody na powiadomienia dla subbi")
        defer { center.removeAllPendingNotificationRequests() }

        let payment = Date.now.addingTimeInterval(5 * 86_400).rounded()
        let store = SubscriptionStore(defaults: freshDefaults(reminders: true))
        let a = makeSub("A", first: payment), b = makeSub("B", first: payment.addingTimeInterval(3600))
        store.replaceSubscriptions([a, b])
        #expect(await pending().count == 6)

        store.reminderHours = 48
        let fire = await pending().compactMap { ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() }.min()
        #expect(abs((fire ?? .distantPast).timeIntervalSince(payment.addingTimeInterval(-48 * 3600))) < 1)

        store.deactivate(a)
        #expect(await pending().count == 3, "dezaktywowana nie przypomina")

        store.remindersEnabled = false
        #expect(await pending().isEmpty)
    }
}

private extension Date {
    /// Pełne sekundy – wyzwalacz powiadomienia ma dokładność do sekundy.
    func rounded() -> Date { Date(timeIntervalSince1970: timeIntervalSince1970.rounded(.down)) }
}
