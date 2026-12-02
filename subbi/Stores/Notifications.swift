import Foundation
import UserNotifications
import AudioToolbox
import UIKit

enum NotificationManager {
    /// Domyślna godzina płatności w formularzu i danych przykładowych.
    /// Przypomnienia liczone są od faktycznej godziny płatności zapisanej w subskrypcji.
    static let dueHour = 9

    static func requestAuthorization() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// Planuje przypomnienia o najbliższych płatnościach.
    /// - Parameter hoursBefore: ile godzin przed płatnością ma przyjść powiadomienie
    ///   (24 = dokładnie 24 godziny wcześniej itd.).
    static func reschedule(_ subs: [Subscription],
                           enabled: Bool,
                           hoursBefore: Int,
                           money: (Double) -> String) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard enabled else { return }

        let hours = max(1, hoursBefore)
        let cal = AppCal.cal
        let start = cal.startOfDay(for: .now)
        guard let end = cal.date(byAdding: .day, value: 120, to: start) else { return }

        // Moment powiadomienia zapisany w UTC, żeby zmiana czasu ani strefy go nie przesunęła.
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt

        let when = whenText(hoursBefore: hours)

        for sub in subs {
            for (date, price) in sub.charges(from: start, to: end).prefix(3) {
                // `date` zawiera godzinę płatności – odejmujemy od niej dokładnie tyle godzin, ile ustawiono.
                let fire = date.addingTimeInterval(-Double(hours) * 3600)
                guard fire > .now else { continue }

                let comps = utc.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second],
                                               from: fire)

                let content = UNMutableNotificationContent()
                content.title = String(localized: "Zbliża się płatność", bundle: .appLanguage)
                content.body = String(localized: "\(sub.name): \(money(price)) – \(when)", bundle: .appLanguage)
                content.sound = .default

                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                let id = "\(sub.id.uuidString)-\(Int(date.timeIntervalSince1970))"
                center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
        }
    }

    // MARK: - Teksty

    private static func whenText(hoursBefore h: Int) -> String {
        switch h {
        case 24: return String(localized: "jutro", bundle: .appLanguage)
        default:
            // „za 3 dni” / „in 3 days”, „za 2 godziny” / „in 2 hours” (odmiana w Plural)
            let amount = h % 24 == 0 ? Plural.days(h / 24) : Plural.hours(h)
            return String(localized: "za \(amount)", bundle: .appLanguage)
        }
    }
}

enum SoundManager {
    /// Krótki sygnał potwierdzający kluczową akcję (np. dodanie subskrypcji).
    static func success(enabled: Bool) {
        guard enabled else { return }
        AudioServicesPlaySystemSound(1057)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func tap(enabled: Bool) {
        guard enabled else { return }
        AudioServicesPlaySystemSound(1104)
    }
}
