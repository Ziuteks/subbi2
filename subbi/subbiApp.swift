import SwiftUI

@main
struct subbiApp: App {
    @State private var store: SubscriptionStore
    @State private var auth: AuthStore
    /// Wybrana zakładka – trzymana tutaj, żeby przetrwała przebudowę widoków po zmianie języka.
    @State private var tab: AppTab = .home
    /// Animacja startowa – tylko przy uruchomieniu aplikacji (nie przy powrocie z tła ani zmianie języka).
    @State private var showSplash = true
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        if let (store, auth) = TestMode.makeStores() {
            _store = State(initialValue: store)
            _auth = State(initialValue: auth)
            _showSplash = State(initialValue: false)
            Self.configureAppearance()
            return
        }
        #endif
        let store = SubscriptionStore()
        _store = State(initialValue: store)
        _auth = State(initialValue: AuthStore(store: store))
        Self.configureAppearance()
    }

    private static func configureAppearance() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(Theme.card)
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance

        let nav = UINavigationBarAppearance()
        nav.configureWithTransparentBackground()
        nav.titleTextAttributes = [.foregroundColor: UIColor.white]
        nav.largeTitleTextAttributes = [.foregroundColor: UIColor.white]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = nav
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                Group {
                    if auth.isLoggedIn {
                        ContentView(store: store, auth: auth, selection: $tab)
                            .onAppear {
                                if store.remindersEnabled { NotificationManager.requestAuthorization() }
                                store.refreshReminders()
                            }
                    } else {
                        LoginView(auth: auth)
                    }
                }
                // Zmiana języka: nowe locale (daty, kwoty, tłumaczenia Text) i przebudowa całego interfejsu,
                // bo teksty z String(localized:) liczone są w trakcie budowania widoków.
                .environment(\.locale, store.language.locale)
                .id(store.language)
                .environment(store)
                .environment(auth)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .animation(.default, value: auth.isLoggedIn)
                // Przy starcie i każdym powrocie do aplikacji: dosyłamy zmiany i pobieramy stan z serwera.
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active { Task { await auth.refresh() } }
                }

                if showSplash {
                    SplashView(onFinish: finishSplash)
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
        }
    }

    private func finishSplash() {
        guard showSplash else { return }
        withAnimation(.easeOut(duration: 0.45)) { showSplash = false }
    }
}
//

#if DEBUG
/// Tryb testów (tylko Debug). Dane trafiają do osobnego zestawu `UserDefaults`, czyszczonego przy starcie,
/// a token nie jest zapisywany w Keychainie – testy na telefonie nie ruszają danych ani sesji użytkownika.
/// - `-uiTesting`: dane przykładowe i sesja lokalna bez serwera (testy UI),
/// - `-e2eServer <adres>`: start na ekranie logowania, prawdziwy backend pod podanym adresem (testy E2E);
///   z `-e2eAccount <e-mail> <hasło>` aplikacja od razu rejestruje to konto przez `AuthStore.register`
///   (formularza rejestracji nie da się wypełnić automatem – pola `.newPassword` gubią wpisywane znaki),
/// - aplikacja-gospodarz testów jednostkowych/integracyjnych: jak `-uiTesting`.
enum TestMode {
    static let suiteName = "com.kamil-kajta.subbi.tests"

    static func makeStores() -> (SubscriptionStore, AuthStore)? {
        let info = ProcessInfo.processInfo
        let args = info.arguments
        let e2eServer = args.firstIndex(of: "-e2eServer").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
        let isUITest = args.contains("-uiTesting")
        let isTestHost = info.environment["XCTestConfigurationFilePath"] != nil
        guard e2eServer != nil || isUITest || isTestHost else { return nil }

        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defaults.set("pl", forKey: "language")
        defaults.set(false, forKey: "remindersEnabled")
        defaults.set(false, forKey: "soundsEnabled")
        let store = SubscriptionStore(defaults: defaults)

        if let e2eServer {
            let auth = AuthStore(store: store, defaults: defaults, serverURL: e2eServer, usesKeychain: false)
            if let i = args.firstIndex(of: "-e2eAccount"), args.indices.contains(i + 2) {
                let (email, password) = (args[i + 1], args[i + 2])
                Task {
                    do { try await auth.register(name: "Test E2E", email: email, password: password) }
                    catch { auth.notice = error.localizedDescription } // widoczne na ekranie logowania
                }
            }
            return (store, auth)
        }
        let user = AuthUser(id: "ui-test", email: "test@example.com", name: "Tester")
        return (store, AuthStore(offlineUser: user, store: store, defaults: defaults))
    }
}
#endif
