# Raport z testów aplikacji Subbi

**Data:** 16 grudnia 2026
**Urządzenie:** iPhone 15 Pro Max (iOS 27.2.1), podłączony kablem
**Backend:** lokalny `subbi-backend` na Macu (`http://192.168.100.68:3000`), baza deweloperska `data/subbi.db`
**Przebieg końcowy:** jedno uruchomienie `xcodebuild test` ze wszystkimi testami, trwało około 6 min 11 s

## Podsumowanie

| Rodzaj testów | Liczba | Zaliczone | Niezaliczone |
|---|---:|---:|---:|
| Integracyjne | 19 | 17 | 2 |
| UI | 5 | 5 | 0 |
| E2E (aplikacja + backend) | 5 | 5 | 0 |
| Wydajnościowe | 3 | 3 | 0 |
| **Razem** | **32** | **30** | **2** |

Oba niezaliczone testy wykazały błędy w aplikacji, a nie w testach. Zgodnie z poleceniem nie poprawiałem ich, tylko opisałem w rozdziale [Wykryte błędy](#wykryte-błędy).

---

## 1. Testy integracyjne

Testy z tej grupy sprawdzają, jak kilka części aplikacji działa razem. Działają bez interfejsu, w procesie aplikacji na telefonie (target `subbiTests`, Swift Testing).

### 1.1 Historia płatności, magazyn danych i statystyki

Sprawdzają współpracę modelu `Subscription` z historią `payments`, magazynu `SubscriptionStore`, zapisu w `UserDefaults` oraz danych dla kalendarza i wykresów (`HistoryIntegrationTests.swift`).

| Test | Wynik | Wniosek |
|---|---|---|
| Zmiana ceny: kalendarz i wykres pokazują starą cenę wstecz, a nową od najbliższej płatności | ✅ Zaliczony | Zmiana ceny działa zgodnie z założeniem. Wcześniejsze miesiące mają w kalendarzu i na wykresie starą cenę, nowa obowiązuje od najbliższej płatności, a suma miesięczna na ekranie głównym od razu pokazuje nową kwotę. |
| Dezaktywacja i aktywacja: płatności znikają z przyszłości, zostają w przeszłości i wracają od nowej daty | ✅ Zaliczony | Po dezaktywacji suma miesięczna spada do 0, a przyszłe płatności znikają. Płatności sprzed dezaktywacji zostają w historii. Po aktywacji historia ma 2 okresy, a pierwsza płatność wypada w wybranym dniu. |
| Aktywacja w dniu, w którym była już płatność: najbliższa płatność to pierwsza z nowego okresu | ❌ Niezaliczony | **Wykryty błąd nr 2.** Jako „najbliższą płatność” aplikacja pokazuje płatność, która odbyła się dziś przed dezaktywacją, w zakończonym okresie. Otrzymano 16.12 15:20, oczekiwano 26.12 (data aktywacji). |
| Historia przetrwa ponowne uruchomienie aplikacji (zapis w UserDefaults) | ✅ Zaliczony | Po ponownym utworzeniu magazynu lista jest identyczna: historia cen, kategoria, nieaktywne subskrypcje, waluta EUR i formatowanie „€”. |
| Okres roczny → miesięczny: koszt miesięczny i płatności w kalendarzu | ✅ Zaliczony | Koszt miesięczny przelicza się poprawnie (240 zł/rok → 20 zł/mies., potem 30 zł/mies.). Nowy okres miesięczny zaczyna się dopiero w rocznicy płatności rocznej. |
| Zmiana języka: kwoty i daty w nowym języku, wybór zapisany | ✅ Zaliczony | Po przełączeniu na angielski formaty zmieniają się od razu („Dziś” → „Today”, „22,99” → „22.99”), a wybór zostaje zapisany. |

### 1.2 Logowanie i synchronizacja z podstawionym serwerem

Sprawdzają `AuthStore`, `APIClient` i `SubscriptionStore` razem, bez prawdziwej sieci. Serwer zastępuje `StubURLProtocol`, który zapisuje każde wysłane żądanie, więc da się sprawdzić, co dokładnie aplikacja wysłała (`SyncIntegrationTests.swift`).

| Test | Wynik | Wniosek |
|---|---|---|
| Logowanie na konto z danymi: lista z serwera zastępuje lokalną, nic nie jest wysyłane | ✅ Zaliczony | Lista z serwera, razem z historią zmian ceny, trafia na telefon bez zmian. Aplikacja nie odsyła jej z powrotem, a token idzie w nagłówku `Authorization`. |
| Rejestracja (puste konto): lokalna lista trafia na serwer | ✅ Zaliczony | Gdy konto jest puste, aplikacja wysyła na serwer listę z telefonu (`PUT /subscriptions`), a treść żądania odpowiada lokalnym danym. |
| Zmiana w aplikacji: po krótkim opóźnieniu wysyłana jest cała lista | ✅ Zaliczony | Dwie szybkie zmiany dają jedno żądanie, a wysyłana jest pełna, aktualna lista. Flaga `sync.dirty` jest ustawiana przy zmianie i czyszczona po wysłaniu. |
| Błąd sieci przy wysyłaniu: zmiany czekają, a odświeżenie ich nie nadpisuje | ✅ Zaliczony | Bez sieci zmiana zostaje lokalnie i jest oznaczona do wysłania, a odświeżenie jej nie nadpisuje. Gdy sieć wraca, zmiana zostaje wysłana. Dane się nie gubią. |
| Odświeżenie pobiera zmiany z innego urządzenia | ✅ Zaliczony | Powrót do aplikacji pobiera aktualną listę i profil (np. zmienione imię) i nie wysyła ich z powrotem. |
| 401 przy odświeżeniu kończy sesję, czyści dane i pokazuje komunikat | ✅ Zaliczony | Po wygaśnięciu tokenu użytkownik jest wylogowany, dane znikają z telefonu i pojawia się komunikat „Sesja wygasła. Zaloguj się ponownie.” |
| Wylogowanie najpierw wysyła niezsynchronizowane zmiany, potem czyści urządzenie | ✅ Zaliczony | Zmiana zrobiona tuż przed wylogowaniem, jeszcze przed upływem opóźnienia, trafia na serwer. Wylogowanie nie gubi danych. |
| Błędne hasło: komunikat serwera, brak sesji, lokalne dane nietknięte | ✅ Zaliczony | Komunikat serwera dociera do użytkownika bez zmian, a nieudane logowanie nie rusza danych na telefonie. |

### 1.3 Synchronizacja z prawdziwym backendem

Testy łączą się z lokalnym `subbi-backend` i każdy zakłada własne konto (`BackendIntegrationTests.swift`). Dwa niezależne zestawy `AuthStore` i `SubscriptionStore` udają dwa urządzenia jednego użytkownika.

| Test | Wynik | Wniosek |
|---|---|---|
| Dwa urządzenia: historia zmian z jednego trafia przez serwer na drugie bez strat | ❌ Niezaliczony | **Wykryty błąd nr 1.** Struktura danych przeszła poprawnie: Netflix ma 2 okresy cenowe (43 → 49 zł), Spotify jest nieaktywne i jest nowa subskrypcja roczna. Daty na drugim urządzeniu różnią się jednak od dat na pierwszym o ułamki sekundy, bo przy wysyłce gubione są milisekundy. |
| Usunięcie na jednym urządzeniu znika na drugim po odświeżeniu | ✅ Zaliczony | Usunięcie przechodzi przez serwer: po odświeżeniu drugie urządzenie ma tylko pozostałą subskrypcję. |
| Serwer odrzuca cenę powyżej limitu: aplikacja pokazuje błąd i zachowuje zmianę | ✅ Zaliczony | Backend odrzuca cenę 10 001 zł. Aplikacja przechodzi w stan „błąd synchronizacji” z komunikatem serwera, nie wylogowuje użytkownika i nie gubi zmiany. |

### 1.4 Przypomnienia w systemie iOS

Testy uruchamiają magazyn razem z `NotificationManager` i prawdziwym `UNUserNotificationCenter` na telefonie (`NotificationIntegrationTests.swift`).

| Test | Wynik | Wniosek |
|---|---|---|
| Włączone przypomnienia: po 1 powiadomieniu na płatność, dokładnie N godzin wcześniej, z ceną | ✅ Zaliczony | System dostaje 3 powiadomienia (3 najbliższe płatności). Pierwsze przychodzi dokładnie 24 h przed płatnością, z dokładnością do sekundy, a jego treść zawiera nazwę i cenę. |
| Zmiana ustawienia godzin, dezaktywacja i wyłączenie przypomnień aktualizują system | ✅ Zaliczony | Każda zmiana od razu przebudowuje zaplanowane powiadomienia: 48 h zamiast 24 h, brak przypomnień dla dezaktywowanej subskrypcji, a po wyłączeniu przypomnień system nie ma żadnych. |

---

## 2. Testy UI

Aplikacja jest sterowana z zewnątrz (XCUITest, target `subbiUITests`). Startuje w trybie testowym `-uiTesting`, czyli z przykładowymi danymi w osobnym magazynie, bez serwera i bez animacji startowej (`SubbiUITests.swift`).

| Test | Wynik | Wniosek |
|---|---|---|
| Ekran główny i przełączanie zakładek | ✅ Zaliczony (15,1 s) | Ekran główny pokazuje wydatki i następną płatność, a wszystkie 4 zakładki otwierają właściwe ekrany. |
| Dodanie subskrypcji z walidacją | ✅ Zaliczony (16,5 s) | Pustego formularza nie da się zapisać. Cena 10 001 pokazuje komunikat o limicie i blokuje zapis, a po poprawce na 15 subskrypcja pojawia się na liście. |
| Formularz edycji: tylko 4 pola i zapis ceny | ✅ Zaliczony (13,5 s) | Edycja pokazuje tylko nazwę, cenę, okres i kategorię, bez dat. Po zmianie ceny pojawia się informacja „Zmiana obowiązuje od najbliższej płatności”, a lista pokazuje nową cenę. |
| Dezaktywacja i aktywacja | ✅ Zaliczony (16,7 s) | Przytrzymanie wiersza otwiera potwierdzenie i subskrypcja przechodzi do sekcji „Nieaktywne”. Jej cena jest wtedy zablokowana w edycji. Ponowne przytrzymanie i „Aktywuj” przywracają ją na listę aktywnych. |
| Usunięcie subskrypcji przesunięciem | ✅ Zaliczony (9,9 s) | Przesunięcie wiersza w lewo i „Usuń” usuwają subskrypcję z listy. |

---

## 3. Testy E2E: cała aplikacja razem z backendem

Każdy test klika po prawdziwej aplikacji na telefonie, która łączy się z lokalnym backendem. Aplikacja startuje z `-e2eServer <adres>`: pusty, osobny magazyn, ekran logowania, token poza Keychainem. Każdy test używa własnego, pustego konta.

Zapis na serwerze test sprawdza zawsze tak samo. Po akcji wylogowuje się, co czyści dane na telefonie, a potem loguje się ponownie, więc widoczna lista pochodzi wyłącznie z backendu. Wyniki dodatkowo sprawdziłem bezpośrednio w bazie `subbi.db` (`EndToEndTests.swift`).

| Test | Wynik | Wniosek |
|---|---|---|
| Pierwsze logowanie na puste konto wysyła lokalne subskrypcje | ✅ Zaliczony (49,7 s) | Po zalogowaniu na puste konto 6 subskrypcji z telefonu trafia na serwer i wraca po ponownym zalogowaniu. W bazie jest 6 wierszy. |
| **Dodanie** subskrypcji | ✅ Zaliczony (48,6 s) | Subskrypcja „E2E Dodana” za 15 zł zapisuje się na serwerze i wraca po ponownym zalogowaniu z poprawną ceną. W bazie jest 7. subskrypcja z jednym okresem po 15 zł. |
| **Aktualizacja** subskrypcji (nazwa i cena) | ✅ Zaliczony (55,6 s) | Nowa nazwa „Netflix Premium” i cena 30 zł wracają z serwera, a stara nazwa znika. Historia w bazie się zgadza: okres po 22,99 zł zamknięty w dniu najbliższej płatności (23.12) i nowy okres po 30 zł od tego dnia. |
| **Usunięcie** subskrypcji | ✅ Zaliczony (52,1 s) | Subskrypcja usunięta z formularza edycji, po potwierdzeniu, nie wraca po ponownym zalogowaniu. W bazie zostało 5 subskrypcji, bez YouTube. |
| Dezaktywacja subskrypcji | ✅ Zaliczony (52,7 s) | Stan nieaktywny jest zapisywany na serwerze (w bazie jest data `end_date`). Po ponownym zalogowaniu subskrypcja jest nieaktywna, a jej cena zablokowana w edycji. |

**Ograniczenie:** rejestracji nie da się przejść przez interfejs automatem, dlatego konta testowe zakładałem wcześniej przez API (`POST /auth/register`). Pola hasła w rejestracji mają `.textContentType(.newPassword)`. iOS włącza dla nich automatyczne silne hasło, a ono gubi znaki wpisywane przez XCUITest (z 8 znaków zostaje 1). W trybie logowania, z typem `.password`, wpisywanie działa poprawnie.

Sprawdziłem to porównaniem: po chwilowej zmianie typu pola na `.password` (cofniętej po próbie) automat wpisywał całe hasło. To ograniczenie automatyzacji, a nie błąd aplikacji, bo człowiek wpisuje hasło normalnie. Rejestrację przez `AuthStore` z prawdziwym serwerem sprawdzają testy z punktu 1.3.

---

## 4. Testy wydajnościowe

Każdy pomiar to 5 powtórzeń w XCTest `measure` na iPhonie 15 Pro Max, w kompilacji Debug.

| Test | Wynik | Wniosek |
|---|---|---|
| Czas uruchomienia aplikacji (`XCTApplicationLaunchMetric`, zimny start) | ✅ Zaliczony: średnio **0,605 s** (0,573–0,639 s, odchylenie 3,6%) | Start jest szybki, wyraźnie poniżej 1 s. W pierwszym, rozgrzewkowym przebiegu średnia wyniosła 0,917 s przy odchyleniu 10,8%, bo pierwsze uruchomienie po instalacji jest wolniejsze. Pomiar nie obejmuje animacji startowej, która w trybie testowym jest wyłączona. |
| Obliczenia statystyk: 200 subskrypcji, każda z 4 okresami cenowymi | ✅ Zaliczony: średnio **27 ms** (odchylenie 0,7%) | Wykres z 6 miesięcy, kalendarz miesiąca, sumy i lista najbliższych płatności liczą się w 27 ms, mimo że nic nie jest zapamiętywane. Przy typowej liczbie subskrypcji (10–20) to ułamek milisekundy, więc cache nie jest potrzebny. |
| Zapis i odczyt JSON: 1000 subskrypcji z historią | ✅ Zaliczony: średnio **21 ms**, szczyt pamięci **48 MB** | Kodowanie i dekodowanie całej listy, tak jak przy zapisie w `UserDefaults` i synchronizacji, jest szybkie i stabilne (odchylenie 0,5%). Wysyłanie całej listy przy każdej zmianie nie jest problemem wydajnościowym. |

---

## Wykryte błędy

### Błąd nr 1: przy wysyłce na serwer daty tracą ułamki sekund

- **Wykrył go test:** „Dwa urządzenia: historia zmian z jednego trafia przez serwer na drugie bez strat”.
- **Opis:** `APIClient` koduje daty przez `JSONEncoder` z `dateEncodingStrategy = .iso8601`, a ta strategia pomija milisekundy. Serwer zapisuje więc np. `2026-12-16T15:13:13.000Z`, a telefon, który wysłał zmianę, nadal ma `15:13:13.437`. Dotyczy to głównie dat z „teraz”, czyli dezaktywacji (`deactivate(now: .now)`), oraz dat utworzonych w kodzie.
- **Skutek:** do najbliższego odświeżenia urządzenie, które zrobiło zmianę, ma inne dane niż serwer i inne urządzenia, choć różnica jest poniżej 1 s. Dla użytkownika jest to dziś niewidoczne. Może jednak dawać fałszywe różnice przy porównywaniu list i rzadkie przypadki brzegowe przy porównywaniu chwil (np. dezaktywacja a płatność w tej samej sekundzie).
- **Waga:** niska.
- **Gdzie:** `subbi/Stores/APIClient.swift`, statyczny `encoder`.

### Błąd nr 2: po ponownej aktywacji „najbliższa płatność” może wskazywać płatność z zakończonego okresu

- **Wykrył go test:** „Aktywacja w dniu, w którym była już płatność: najbliższa płatność to pierwsza z nowego okresu”.
- **Odtworzenie:**
  1. Subskrypcja ma płatność dziś o 15:20.
  2. O 16:20 użytkownik ją dezaktywuje.
  3. Następnie aktywuje ją ponownie z pierwszą płatnością 26.12.
- **Oczekiwane:** najbliższa płatność to 26.12.
- **Otrzymane:** najbliższa płatność to dziś, 15:20. Na ekranie głównym pojawia się „Następna płatność: Dziś”, choć ta płatność już się odbyła i należała do zakończonego okresu.
- **Przyczyna:** `Subscription.nextPayment()` liczy płatności od północy bieżącego dnia (`startOfDay`) we wszystkich okresach historii i sprawdza tylko, czy subskrypcja jest teraz aktywna.
- **Waga:** niska. Przypadek występuje tylko w dniu płatności, ale może mylić użytkownika, bo dotyczy ekranu głównego i listy „najbliższych płatności”.
- **Gdzie:** `subbi/Models/Models.swift`, `Subscription.nextPayment(after:)`.

### Obserwacje (nie błędy)

- **Okno „Zachować hasło?”.** Po zalogowaniu iOS pokazuje je kilka sekund później, a podpowiedź haseł może zasłonić przycisk „Zaloguj się”. To zachowanie systemu; testy E2E je obsługują (zamykają okno przyciskiem „Nie teraz” i wysyłają formularz klawiszem Return).
- **Zakładka po ponownym logowaniu.** Aplikacja wraca na ostatnio wybraną zakładkę (np. Ustawienia), a nie na ekran główny. To zgodne z zamierzonym zachowaniem, bo zakładka jest celowo zachowywana w `subbiApp`.

---

## Środowisko i przygotowanie

- **Ochrona Twoich danych na telefonie.** Dodałem tryb testowy (`TestMode` w `subbiApp.swift`, tylko w wersji Debug):
  - osobny zestaw `UserDefaults`, czyszczony przy każdym starcie;
  - token nie jest zapisywany w Keychainie;
  - `-uiTesting` uruchamia sesję lokalną bez serwera;
  - `-e2eServer <adres>` uruchamia prawdziwy backend pod podanym adresem.

  Twoja lista subskrypcji, ustawienia i zalogowanie zostały nietknięte.
- **Zmiany w aplikacji na potrzeby testów:**
  - magazyny przyjmują `UserDefaults` z zewnątrz (`SubscriptionStore(defaults:)`, `AuthStore(store:defaults:serverURL:usesKeychain:)`);
  - doszła sesja offline `AuthStore(offlineUser:…)`;
  - dodałem identyfikatory dostępności dla testów UI: `home.*`, `form.*`, `row.<nazwa>`, `activate`, `login.*`, `settings.logout*`.

  Logika aplikacji się nie zmieniła.
- **Efekt uboczny:** testy przypomnień czyszczą zaplanowane powiadomienia Subbi na telefonie. Wrócą przy najbliższym zwykłym uruchomieniu aplikacji.
- **Baza backendu:**
  - Testy korzystały z bazy deweloperskiej `subbi-backend/data/subbi.db`. Przed startem zastosowałem do niej oczekujące migracje (`payments_history` i `subscription_deactivated_at`).
  - Kopię bazy sprzed testów zapisałem w katalogu tymczasowym sesji.
  - Konta testowe mają adresy `e2e-*@subbi.test` i `it-*@subbi.test` i zostały w bazie.
- **Jak uruchomić testy:**
  1. Uruchom backend poleceniem `npm run dev` w `subbi-backend`.
  2. Załóż konta E2E przez `POST /auth/register` (adres `e2e-<przebieg>-<nazwa testu małymi literami>@subbi.test`, hasło `haslo-e2e-123`).
  3. Uruchom testy:

  ```sh
  TEST_RUNNER_SUBBI_E2E_SERVER=http://<IP Maca>:3000 TEST_RUNNER_SUBBI_E2E_RUN=<przebieg> \
  xcodebuild test -project subbi.xcodeproj -scheme subbi -destination 'id=<UDID>' \
    -allowProvisioningUpdates -parallel-testing-enabled NO
  ```

  Bez tych zmiennych testy z prawdziwym backendem i E2E są pomijane, a pozostałe działają normalnie.
