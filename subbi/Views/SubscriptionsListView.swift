import SwiftUI
import Charts

/// „Moje subskrypcje" – lista aktywnych usług z podsumowaniem i mini wykresem trendu.
struct SubscriptionsListView: View {
    var store: SubscriptionStore
    /// Subskrypcja otwarta do edycji.
    @State private var editing: Subscription?
    /// Subskrypcja, o której dezaktywację pytamy (po przytrzymaniu wiersza).
    /// Zostaje ustawiona po zamknięciu okienka, żeby nazwa w tytule nie znikła w trakcie jego chowania.
    @State private var deactivating: Subscription?
    @State private var showDeactivate = false
    /// Nieaktywna subskrypcja, którą aktywujemy ponownie (okienko z datą pierwszej płatności).
    @State private var activating: Subscription?
    /// Wiersz przyciemniony w trakcie naciskania.
    @State private var pressedID: UUID?

    private var totals: [MonthTotal] { store.monthTotals(last: 6) }

    private var change: Double {
        guard totals.count >= 2 else { return 0 }
        return totals[totals.count - 1].amount - totals[totals.count - 2].amount
    }

    var body: some View {
        List {
            Section {
                header
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            Section {
                ForEach(store.upcoming, id: \.sub.id) { item in
                    // Gesty zamiast Button: po przytrzymaniu Button wykonałby jeszcze zwykłe dotknięcie.
                    row(item.sub, store.dayText(item.date))
                        .opacity(pressedID == item.sub.id ? 0.6 : 1)
                        .onTapGesture { editing = item.sub }
                        .onLongPressGesture(minimumDuration: 0.5) {
                            askToDeactivate(item.sub)
                        } onPressingChanged: { pressing in
                            pressedID = pressing ? item.sub.id : nil
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { editing = item.sub }
                        .accessibilityAction(named: Text("Dezaktywuj")) { askToDeactivate(item.sub) }
                        .accessibilityIdentifier("row.\(item.sub.name)")
                        .listRowBackground(Theme.card)
                        .swipeActions { deleteAction(item.sub) }
                }
            } header: {
                HStack {
                    Text("Aktywne subskrypcje")
                    Spacer()
                    Text("\(store.activeSubscriptions.count)")
                }
            } footer: {
                Label("Posortowane według daty płatności", systemImage: "arrow.up.arrow.down")
                    .font(.caption)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)
            }

            if !store.inactiveSubscriptions.isEmpty {
                Section {
                    ForEach(store.inactiveSubscriptions) { sub in
                        // Jak wyżej: dotknięcie – edycja, przytrzymanie – ponowna aktywacja.
                        row(sub, inactiveText(sub))
                            .grayscale(1)
                            .opacity(pressedID == sub.id ? 0.3 : 0.5)
                            .onTapGesture { editing = sub }
                            .onLongPressGesture(minimumDuration: 0.5) {
                                activating = sub
                            } onPressingChanged: { pressing in
                                pressedID = pressing ? sub.id : nil
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { editing = sub }
                            .accessibilityAction(named: Text("Aktywuj")) { activating = sub }
                            .accessibilityIdentifier("row.\(sub.name)")
                            .listRowBackground(Theme.card)
                            .swipeActions { deleteAction(sub) }
                    }
                } header: {
                    HStack {
                        Text("Nieaktywne subskrypcje")
                        Spacer()
                        Text("\(store.inactiveSubscriptions.count)")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .screenBackground()
        .navigationTitle("Moje subskrypcje")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { sub in
            AddSubscriptionView(store: store, editing: sub)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .alert(Text("Dezaktywować „\(deactivating?.name ?? "")”?"), isPresented: $showDeactivate,
               presenting: deactivating) { sub in
            Button("Dezaktywuj", role: .destructive) {
                withAnimation { store.deactivate(sub) }
            }
            Button("Anuluj", role: .cancel) {}
        } message: { _ in
            Text("Kolejne płatności nie będą naliczane, a dotychczasowe zostaną na wykresie. Subskrypcję możesz później aktywować ponownie, przytrzymując ją na liście.")
        }
        .sheet(item: $activating) { sub in
            ActivationSheet(store: store, sub: sub)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Miesięczne wydatki")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.muted)
                Spacer()
            }
            HStack(alignment: .center) {
                Text(store.money(store.monthlyTotal))
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Spacer()
                Chart(totals) { item in
                    LineMark(x: .value("Miesiąc", item.date), y: .value("Kwota", item.amount))
                        .foregroundStyle(Theme.accent)
                        .interpolationMethod(.catmullRom)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(width: 90, height: 40)
            }
            changeLabel
        }
        .cardStyle()
    }

    @ViewBuilder
    private var changeLabel: some View {
        if abs(change) < 0.005 {
            Text("Bez zmian w porównaniu z poprzednim miesiącem")
                .font(.caption)
                .foregroundStyle(Theme.muted)
        } else if change < 0 {
            Text("▼ \(store.money(-change)) mniej niż w poprzednim miesiącu")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.accent)
        } else {
            Text("▲ \(store.money(change)) więcej niż w poprzednim miesiącu")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.alert)
        }
    }

    private func askToDeactivate(_ sub: Subscription) {
        deactivating = sub
        showDeactivate = true
    }

    private func deleteAction(_ sub: Subscription) -> some View {
        Button(role: .destructive) {
            withAnimation { store.delete(sub) }
        } label: {
            Label("Usuń", systemImage: "trash")
        }
    }

    private func inactiveText(_ sub: Subscription) -> String {
        let date = (sub.deactivatedAt ?? .now).formatted(.dateTime.day().month(.abbreviated).year().locale(AppCal.locale))
        return String(localized: "Nieaktywna od \(date)", bundle: .appLanguage)
    }

    private func row(_ sub: Subscription, _ subtitle: String) -> some View {
        HStack(spacing: 12) {
            ServiceIcon(symbol: sub.iconSymbol, color: sub.color, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(sub.name).font(.subheadline.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(store.money(sub.price)).font(.subheadline.weight(.semibold))
                Text(sub.period.adverb)
                    .font(.caption2)
                    .foregroundStyle(Theme.muted)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle()) // cały wiersz reaguje na dotknięcie, także puste miejsce
    }
}

/// Okienko ponownej aktywacji: wybór daty i godziny pierwszej płatności nowego okresu.
/// Cena i okres są takie jak przed dezaktywacją (można je potem zmienić w edycji).
private struct ActivationSheet: View {
    var store: SubscriptionStore
    let sub: Subscription
    @Environment(\.dismiss) private var dismiss
    @State private var firstPayment: Date

    init(store: SubscriptionStore, sub: Subscription) {
        self.store = store
        self.sub = sub
        _firstPayment = State(initialValue: max(.now, sub.deactivatedAt ?? .now))
    }

    /// Najwcześniejsza możliwa data – moment dezaktywacji (okresy w historii nie mogą na siebie nachodzić).
    private var earliest: Date { sub.deactivatedAt ?? .now }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                ServiceIcon(symbol: sub.iconSymbol, color: sub.color, size: 56)

                VStack(spacing: 0) {
                    HStack {
                        Text("Data pierwszej płatności")
                        Spacer()
                        DatePicker("Data pierwszej płatności", selection: $firstPayment, in: earliest...,
                                   displayedComponents: .date)
                            .labelsHidden()
                            .environment(\.locale, AppCal.locale)
                    }
                    .padding(.vertical, 8)
                    Divider().overlay(Color.white.opacity(0.1))
                    HStack {
                        Text("Godzina płatności")
                        Spacer()
                        DatePicker("Godzina płatności", selection: $firstPayment, in: earliest...,
                                   displayedComponents: .hourAndMinute)
                            .labelsHidden()
                            .environment(\.locale, AppCal.locale)
                    }
                    .padding(.vertical, 8)
                }
                .padding(.horizontal, 16)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                Text("Od wybranej daty: \(store.money(sub.price)) \(sub.period.adverb).")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    withAnimation { store.reactivate(sub, firstPayment: firstPayment) }
                    dismiss()
                } label: {
                    Label("Aktywuj", systemImage: "arrow.clockwise")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(DimmingButtonStyle())
                .accessibilityIdentifier("activate")

                Spacer(minLength: 0)
            }
            .padding(16)
            .screenBackground()
            .navigationTitle(Text("Aktywuj „\(sub.name)”"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Anuluj") { dismiss() }
                }
            }
        }
    }
}
