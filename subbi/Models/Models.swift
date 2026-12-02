import SwiftUI

nonisolated enum AppCal {
    private static let calendars: [AppLanguage: Calendar] = Dictionary(uniqueKeysWithValues: AppLanguage.allCases.map { lang in
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2 // poniedziałek
        c.locale = lang.locale
        return (lang, c)
    })

    /// Kalendarz i locale zależą od języka wybranego w aplikacji.
    static var cal: Calendar { calendars[AppLanguage.current]! }
    static var locale: Locale { AppLanguage.current.locale }

    static func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d)) ?? .now
    }
}

enum BillingPeriod: String, Codable, CaseIterable, Identifiable {
    case month, year
    var id: String { rawValue }
    var title: String { self == .month ? String(localized: "Miesiąc", bundle: .appLanguage) : String(localized: "Rok", bundle: .appLanguage) }
    var adverb: String { self == .month ? String(localized: "miesięcznie", bundle: .appLanguage) : String(localized: "rocznie", bundle: .appLanguage) }
    var component: Calendar.Component { self == .month ? .month : .year }
}

enum SubCategory: String, Codable, CaseIterable, Identifiable {
    case entertainment, tools, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .entertainment: return String(localized: "Rozrywka", bundle: .appLanguage)
        case .tools: return String(localized: "Narzędzia", bundle: .appLanguage)
        case .other: return String(localized: "Inne", bundle: .appLanguage)
        }
    }
    var color: Color {
        switch self {
        case .entertainment: return Color(hex: 0xFF3B30)
        case .tools: return Color(hex: 0x0A84FF)
        case .other: return Color(hex: 0xFF9F0A)
        }
    }
}

/// Okres rozliczeń – wpis historii subskrypcji (tabela `payments` w subbi-backend).
/// Płatności `price` co `period` wypadają w `startDate`, `startDate` + okres, … przed `endDate`.
struct Payment: Codable, Hashable {
    /// Pierwsza płatność w tym okresie (z godziną płatności).
    var startDate: Date
    /// Koniec okresu – zmiana ceny/okresu albo dezaktywacja; nil = trwa (tylko ostatni wpis).
    var endDate: Date?
    var price: Double
    var period: BillingPeriod

    /// Daty płatności w przedziale [start, end), najdalej do `endDate`.
    func dates(from start: Date, to end: Date) -> [Date] {
        let end = min(end, endDate ?? end)
        var result: [Date] = []
        var n = 0
        // Zawsze od `startDate` (a nie od poprzedniej daty), więc 31 stycznia daje 28 lutego i znów 31 marca.
        while let d = AppCal.cal.date(byAdding: period.component, value: n, to: startDate), d < end {
            if d >= start { result.append(d) }
            n += 1
            if n > 5000 { break }
        }
        return result
    }

    /// Pierwsza płatność po chwili `ref` (także po `endDate`, gdyby okres trwał dalej).
    func firstDate(after ref: Date) -> Date? {
        var n = 0
        while let d = AppCal.cal.date(byAdding: period.component, value: n, to: startDate) {
            if d > ref { return d }
            n += 1
            if n > 5000 { return nil }
        }
        return nil
    }
}

struct Subscription: Identifiable, Hashable {
    /// Najwyższa dozwolona cena – ten sam limit sprawdza subbi-backend (`MAX_PRICE`).
    static let maxPrice = 10_000.0

    var id = UUID()
    var name: String
    var category: SubCategory
    var symbol: String
    var colorHex: UInt32
    /// Historia rozliczeń od najstarszej – nigdy pusta. Wpisy następują po sobie bez nakładania się,
    /// a tylko ostatni może trwać (`endDate == nil`). Zmieniana wyłącznie przez `changePlan`,
    /// `deactivate` i `reactivate`, więc wcześniejsze płatności zawsze zachowują swoją cenę.
    var payments: [Payment]

    /// Nowa subskrypcja: jeden okres od pierwszej płatności.
    init(id: UUID = UUID(), name: String, price: Double, period: BillingPeriod, firstPayment: Date,
         category: SubCategory, symbol: String, colorHex: UInt32) {
        self.id = id
        self.name = name
        self.category = category
        self.symbol = symbol
        self.colorHex = colorHex
        payments = [Payment(startDate: firstPayment, price: price, period: period)]
    }

    /// Cena i okres obecne (albo, dla nieaktywnej, ostatnie) – według nich liczone są statystyki i kolejne płatności.
    var price: Double { payments.last?.price ?? 0 }
    var period: BillingPeriod { payments.last?.period ?? .month }
    /// Moment ostatniej dezaktywacji (nil = aktywna).
    var deactivatedAt: Date? { payments.last?.endDate }

    var isActive: Bool { deactivatedAt == nil }
    var color: Color { Color(hex: colorHex) }
    var monthlyCost: Double { period == .month ? price : price / 12 }
    var yearlyCost: Double { period == .month ? price * 12 : price }

    /// Płatności w przedziale [start, end) z ceną obowiązującą w dniu każdej z nich.
    func charges(from start: Date, to end: Date) -> [(date: Date, price: Double)] {
        payments.flatMap { p in p.dates(from: start, to: end).map { (date: $0, price: p.price) } }
    }

    /// Ikona do wyświetlenia: logo marki, jeśli nazwa pasuje do serwisu z katalogu
    /// (także dla subskrypcji zapisanych wcześniej z ikoną SF Symbol), w przeciwnym razie zapisana ikona.
    var iconSymbol: String { Service.matching(name)?.symbol ?? symbol }

    func nextPayment(after ref: Date = .now) -> Date? {
        guard isActive else { return nil }
        let start = AppCal.cal.startOfDay(for: ref)
        guard let end = AppCal.cal.date(byAdding: .day, value: 400, to: start) else { return nil }
        return charges(from: start, to: end).first?.date
    }

    // MARK: - Zmiany historii

    /// Od kiedy obowiązywałaby zmiana ceny lub okresu: najbliższa płatność po `now`.
    func planChangeDate(now: Date = .now) -> Date? {
        guard isActive else { return nil }
        return payments.last?.firstDate(after: now)
    }

    /// Nowa cena lub okres od najbliższej płatności; wcześniejsze płatności zostają po starej cenie.
    /// Działa tylko dla aktywnej subskrypcji.
    mutating func changePlan(price: Double, period: BillingPeriod, now: Date = .now) {
        guard isActive, price != self.price || period != self.period,
              let next = planChangeDate(now: now) else { return }
        let last = payments.count - 1
        if next > payments[last].startDate {
            // Bieżący okres kończy się na najbliższej płatności, od niej zaczyna się nowy.
            payments[last].endDate = next
            payments.append(Payment(startDate: next, price: price, period: period))
        } else {
            // Bieżący okres nie miał jeszcze żadnej płatności – zmieniamy go w miejscu.
            payments[last].price = price
            payments[last].period = period
            // Powrót do ceny sprzed zaplanowanej zmiany: scalamy z poprzednim okresem.
            if last > 0, payments[last - 1].endDate == payments[last].startDate,
               payments[last - 1].price == price, payments[last - 1].period == period {
                payments.removeLast()
                payments[last - 1].endDate = nil
            }
        }
    }

    /// Dezaktywacja w chwili `now`: od niej nie ma już płatności, wcześniejsze zostają w historii.
    mutating func deactivate(now: Date = .now) {
        guard isActive else { return }
        // Okresy, które jeszcze się nie zaczęły (zaplanowana zmiana ceny, aktywacja z przyszłą datą), przepadają.
        while payments.count > 1, let last = payments.last, last.startDate > now {
            payments.removeLast()
        }
        let last = payments.count - 1
        // Po usunięciu przyszłej aktywacji subskrypcja jest już nieaktywna od wcześniejszej daty.
        if let end = payments[last].endDate, end <= now { return }
        // Okres bez żadnej płatności zapisujemy jako pusty: początek = koniec.
        payments[last].startDate = min(payments[last].startDate, now)
        payments[last].endDate = now
    }

    /// Ponowna aktywacja: nowy okres z ostatnią ceną i okresem, z pierwszą płatnością w `firstPayment`
    /// (nie wcześniej niż dezaktywacja).
    mutating func reactivate(firstPayment: Date) {
        guard let last = payments.last, let end = last.endDate else { return }
        payments.append(Payment(startDate: max(firstPayment, end), price: last.price, period: last.period))
    }
}

extension Subscription: Codable {
    private enum CodingKeys: String, CodingKey {
        case id, name, category, symbol, colorHex, payments
        // Dawny format (jeden okres): zapis lokalny sprzed historii płatności.
        case price, period, firstPayment, deactivatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        category = try c.decode(SubCategory.self, forKey: .category)
        symbol = try c.decode(String.self, forKey: .symbol)
        colorHex = try c.decode(UInt32.self, forKey: .colorHex)
        if let list = try c.decodeIfPresent([Payment].self, forKey: .payments) {
            guard !list.isEmpty else {
                throw DecodingError.dataCorruptedError(forKey: .payments, in: c, debugDescription: "Pusta historia płatności")
            }
            payments = list
        } else {
            // Migracja: dawne pola tworzą jeden okres (dezaktywacja przed pierwszą płatnością = okres pusty).
            let first = try c.decode(Date.self, forKey: .firstPayment)
            let end = try c.decodeIfPresent(Date.self, forKey: .deactivatedAt)
            payments = [Payment(startDate: min(first, end ?? first), endDate: end,
                                price: try c.decode(Double.self, forKey: .price),
                                period: try c.decode(BillingPeriod.self, forKey: .period))]
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(category, forKey: .category)
        try c.encode(symbol, forKey: .symbol)
        try c.encode(colorHex, forKey: .colorHex)
        try c.encode(payments, forKey: .payments)
    }
}

struct Service: Identifiable {
    var id: String { name }
    let name: String
    let symbol: String
    let colorHex: UInt32
    let category: SubCategory
    let price: Double

    var color: Color { Color(hex: colorHex) }

    /// `symbol` z prefiksem `brand:` to logo z Assets.xcassets/Brands (zob. tools/brand-icons).
    static let catalog: [Service] = [
        Service(name: "Netflix", symbol: "brand:netflix", colorHex: 0xE50914, category: .entertainment, price: 22.99),
        Service(name: "Spotify", symbol: "brand:spotify", colorHex: 0x1DB954, category: .entertainment, price: 11.99),
        Service(name: "YouTube", symbol: "brand:youtube", colorHex: 0xFF0000, category: .entertainment, price: 13.99),
        Service(name: "Adobe", symbol: "brand:adobe", colorHex: 0xFA0F00, category: .tools, price: 52.99),
        Service(name: "iCloud+", symbol: "brand:icloud", colorHex: 0x3B82F6, category: .tools, price: 2.99),
        Service(name: "Apple TV+", symbol: "brand:appletv", colorHex: 0x2C2C2E, category: .entertainment, price: 9.99),
        Service(name: "HBO Max", symbol: "brand:hbomax", colorHex: 0x6C2BD9, category: .entertainment, price: 29.99),
        Service(name: "Prime Video", symbol: "brand:primevideo", colorHex: 0x00A8E1, category: .entertainment, price: 10.99),
        Service(name: "Disney+", symbol: "brand:disneyplus", colorHex: 0x113CCF, category: .entertainment, price: 28.99),
        Service(name: "Microsoft 365", symbol: "brand:microsoft365", colorHex: 0xD83B01, category: .tools, price: 29.99),
        Service(name: "Dropbox", symbol: "brand:dropbox", colorHex: 0x0061FF, category: .tools, price: 49.99),
        Service(name: "Notion", symbol: "brand:notion", colorHex: 0x3A3A3C, category: .tools, price: 39.99),
        Service(name: "Claude", symbol: "brand:claude", colorHex: 0xD97757, category: .tools, price: 20.00),
        Service(name: "ChatGPT", symbol: "brand:chatgpt", colorHex: 0x10A37F, category: .tools, price: 20.00),
        Service(name: "Gemini", symbol: "brand:gemini", colorHex: 0x4285F4, category: .tools, price: 19.99)
    ]

    /// Serwis z katalogu o tej nazwie (bez względu na wielkość liter i spacje na brzegach).
    static func matching(_ name: String) -> Service? {
        let key = name.trimmingCharacters(in: .whitespaces).lowercased()
        return catalog.first { $0.name.lowercased() == key }
    }
}

struct CategoryAmount: Identifiable {
    let category: SubCategory
    let amount: Double
    var id: SubCategory { category }
}

struct MonthTotal: Identifiable {
    let date: Date
    let amount: Double
    var id: Date { date }
}
