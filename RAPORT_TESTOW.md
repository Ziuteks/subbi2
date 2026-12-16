# Raport z testów aplikacji Subbi

**Data:** 16 grudnia 2026
**Urządzenie:** iPhone 15 Pro Max (iOS 27.2.1), podłączony kablem
**Backend (dla testów E2E):** lokalny `subbi-backend` na Macu (`http://192.168.100.68:3000`), baza deweloperska `data/subbi.db`
**Przebieg końcowy:** jedno uruchomienie `xcodebuild test` ze wszystkimi testami, trwało około 6 min

## Podsumowanie

| Rodzaj testów | Liczba | Zaliczone | Niezaliczone |
|---|---:|---:|---:|
| Jednostkowe (4 funkcje) | 23 | 22 | 1 |
| UI | 5 | 5 | 0 |
| E2E (aplikacja + backend) | 5 | 5 | 0 |
| Wydajnościowe | 3 | 3 | 0 |
| **Razem** | **36** | **35** | **1** |

Niezaliczony test wykazał błąd w aplikacji, a nie w teście. Zgodnie z poleceniem nie poprawiałem go, tylko opisałem w rozdziale [Wykryte błędy](#wykryte-błędy).

---

## 1. Testy jednostkowe

Każdy test sprawdza jedną funkcję w oderwaniu od reszty aplikacji: bez interfejsu, magazynu danych, sieci i systemu. Wszystkie daty, łącznie z chwilą „teraz”, są ustalone w teście, więc wyniki nie zależą od dnia uruchomienia. Testy działają w Swift Testing (target `subbiTests`).

Do testów wybrałem 4 funkcje modelu płatności (`subbi/Models/Models.swift`). Od nich zależą kalendarz, wykresy, sumy, przypomnienia i synchronizacja historii z backendem.

### 1.1 `Payment.dates(from:to:)`: daty płatności w okresie

Plik: `PaymentDatesTests.swift`.

| Test | Wynik | Wniosek |
|---|---|---|
| Płatności miesięczne w tym samym dniu miesiąca i o tej samej godzinie | ✅ Zaliczony | Daty wypadają co miesiąc, w tym samym dniu i o tej samej godzinie płatności. |
| Koniec miesiąca: 31.01 → 28.02 → 31.03 → 30.04 | ✅ Zaliczony | Każda data jest liczona od daty startu, a nie od poprzedniej płatności, więc po krótkim lutym płatność wraca na 31. |
| Płatności roczne od 29 lutego | ✅ Zaliczony | W latach zwykłych płatność wypada 28 lutego, a w przestępnym 2028 wraca na 29. |
| Koniec okresu (`endDate`) nie należy do okresu | ✅ Zaliczony | Płatność dokładnie w chwili końca okresu już się nie liczy, więc przy zmianie ceny ta płatność należy do nowego okresu i nie liczy się podwójnie. |
| Granice przedziału: początek wliczony, koniec nie | ✅ Zaliczony | Przedział [od, do) działa poprawnie, więc miesiące w kalendarzu i na wykresie nie nakładają się na siebie. |
| Przedział przed pierwszą płatnością albo pusty okres | ✅ Zaliczony | Brak płatności przed startem oraz w okresie pustym (start = koniec, np. dezaktywacja przed pierwszą płatnością). |

### 1.2 `Subscription.changePlan(price:period:now:)`: zmiana ceny lub okresu

Plik: `ChangePlanTests.swift`.

| Test | Wynik | Wniosek |
|---|---|---|
| Zmiana ceny w trakcie okresu | ✅ Zaliczony | Powstają 2 okresy: 10 zł do 15.04 i 20 zł od 15.04. Płatności styczeń–marzec zostają po 10 zł, od kwietnia są po 20 zł. Historia działa zgodnie z założeniem. |
| Zmiana w chwili płatności | ✅ Zaliczony | Zmiana zrobiona dokładnie o godzinie płatności nie obejmuje jej: nowa cena obowiązuje od następnej. |
| Zmiana okresu z miesięcznego na roczny | ✅ Zaliczony | Okres roczny zaczyna się od najbliższej płatności miesięcznej (15.04), a następna płatność wypada po roku (15.04.2027). |
| Druga zmiana przed startem nowej ceny | ✅ Zaliczony | Poprawka zaplanowanej zmiany nadpisuje ją, zamiast dokładać trzeci okres, więc historia się nie rozrasta. |
| Powrót do starej ceny przed startem zmiany | ✅ Zaliczony | Cofnięcie zaplanowanej zmiany scala historię z powrotem w jeden ciągły okres. |
| Bez zmian ceny i okresu albo dla nieaktywnej | ✅ Zaliczony | Zapis formularza bez zmian nie zmienia historii, a ceny nieaktywnej subskrypcji nie da się zmienić. |

### 1.3 `Subscription.deactivate(now:)`: dezaktywacja

Plik: `DeactivateTests.swift`.

| Test | Wynik | Wniosek |
|---|---|---|
| Płatności do chwili dezaktywacji zostają, kolejnych nie ma | ✅ Zaliczony | Płatności sprzed dezaktywacji (styczeń–marzec) zostają w historii i na wykresach, a kolejnych nie ma. |
| Zaplanowana zmiana ceny, która jeszcze się nie zaczęła, przepada | ✅ Zaliczony | Okres z przyszłą ceną zostaje usunięty, a historia kończy się na chwili dezaktywacji. |
| Subskrypcja bez żadnej płatności | ✅ Zaliczony | Gdy pierwsza płatność była jeszcze w przyszłości, zostaje pusty okres (start = koniec = chwila dezaktywacji), bez płatności. |
| Ponowna dezaktywacja nieaktywnej | ✅ Zaliczony | Drugie wywołanie niczego nie zmienia, data dezaktywacji zostaje pierwotna. |
| Dezaktywacja przed startem zaplanowanej aktywacji | ✅ Zaliczony | Aktywacja z przyszłą datą przepada, a subskrypcja jest nieaktywna od pierwotnej daty (20.03), a nie od nowej. |

### 1.4 `Subscription.nextPayment(after:)`: najbliższa płatność

Wynik tej funkcji pokazuje ekran główny („Następna płatność”) oraz lista najbliższych płatności. Plik: `NextPaymentTests.swift`.

| Test | Wynik | Wniosek |
|---|---|---|
| Aktywna miesięczna | ✅ Zaliczony | Najbliższa płatność wypada w kolejnym miesiącu (15.04). |
| Płatność dziś, jeszcze przed godziną płatności | ✅ Zaliczony | Dzisiejsza płatność, która jeszcze się nie odbyła, jest najbliższa. |
| Roczna: najbliższa rocznica | ✅ Zaliczony | Dla płatności rocznej funkcja zwraca najbliższą rocznicę. |
| Nieaktywna nie ma najbliższej płatności | ✅ Zaliczony | Dla nieaktywnej funkcja zwraca `nil`, więc nie trafia ona do najbliższych płatności. |
| Po ponownej aktywacji: pierwsza płatność nowego okresu | ✅ Zaliczony | Po aktywacji z datą 01.05 najbliższa płatność to 01.05. |
| Aktywacja w dniu, w którym była już płatność | ❌ Niezaliczony | **Wykryty błąd nr 1.** Funkcja zwraca płatność z 15.03 9:00, która odbyła się przed dezaktywacją, w zakończonym okresie. Oczekiwano 25.03 (data aktywacji). |

---

## 2. Testy UI

Aplikacja jest sterowana z zewnątrz (XCUITest, target `subbiUITests`). Startuje w trybie testowym `-uiTesting`, czyli z przykładowymi danymi w osobnym magazynie, bez serwera i bez animacji startowej (`SubbiUITests.swift`).

| Test | Wynik | Wniosek |
|---|---|---|
| Ekran główny i przełączanie zakładek | ✅ Zaliczony (15,1 s) | Ekran główny pokazuje wydatki i następną płatność, a wszystkie 4 zakładki otwierają właściwe ekrany. |
| Dodanie subskrypcji z walidacją | ✅ Zaliczony (16,1 s) | Pustego formularza nie da się zapisać. Cena 10 001 pokazuje komunikat o limicie i blokuje zapis, a po poprawce na 15 subskrypcja pojawia się na liście. |
| Formularz edycji: tylko 4 pola i zapis ceny | ✅ Zaliczony (13,5 s) | Edycja pokazuje tylko nazwę, cenę, okres i kategorię, bez dat. Po zmianie ceny pojawia się informacja „Zmiana obowiązuje od najbliższej płatności”, a lista pokazuje nową cenę. |
| Dezaktywacja i aktywacja | ✅ Zaliczony (16,7 s) | Przytrzymanie wiersza otwiera potwierdzenie i subskrypcja przechodzi do sekcji „Nieaktywne”. Jej cena jest wtedy zablokowana w edycji. Ponowne przytrzymanie i „Aktywuj” przywracają ją na listę aktywnych. |
| Usunięcie subskrypcji przesunięciem | ✅ Zaliczony (9,9 s) | Przesunięcie wiersza w lewo i „Usuń” usuwają subskrypcję z listy. |

---

## 3. Testy E2E: cała aplikacja razem z backendem

Każdy test klika po prawdziwej aplikacji na telefonie, która łączy się z lokalnym backendem. Aplikacja startuje z `-e2eServer <adres> -e2eAccount <e-mail> <hasło>`: osobny magazyn danych, token poza Keychainem. Na start sama rejestruje nowe, unikalne konto testowe przez `AuthStore.register`, tę samą funkcję, której używa formularz rejestracji.

Zapis na serwerze test sprawdza zawsze tak samo. Po akcji wylogowuje się, co czyści dane na telefonie, a potem loguje się ponownie, więc widoczna lista pochodzi wyłącznie z backendu. Wyniki dodatkowo sprawdziłem bezpośrednio w bazie `subbi.db` (`EndToEndTests.swift`).

| Test | Wynik | Wniosek |
|---|---|---|
| Rejestracja wysyła lokalne subskrypcje na serwer | ✅ Zaliczony (49,5 s) | Po rejestracji 6 subskrypcji z telefonu trafia na nowe konto i wraca po ponownym zalogowaniu. W bazie jest 6 wierszy. |
| **Dodanie** subskrypcji | ✅ Zaliczony (48,8 s) | Subskrypcja „E2E Dodana” za 15 zł zapisuje się na serwerze i wraca po ponownym zalogowaniu z poprawną ceną. W bazie jest 7. subskrypcja z jednym okresem po 15 zł. |
| **Aktualizacja** subskrypcji (nazwa i cena) | ✅ Zaliczony (55,8 s) | Nowa nazwa „Netflix Premium” i cena 30 zł wracają z serwera, a stara nazwa znika. Historia w bazie się zgadza: okres po 22,99 zł zamknięty w dniu najbliższej płatności (23.12) i nowy okres po 30 zł od tego dnia. |
| **Usunięcie** subskrypcji | ✅ Zaliczony (52,0 s) | Subskrypcja usunięta z formularza edycji, po potwierdzeniu, nie wraca po ponownym zalogowaniu. W bazie zostało 5 subskrypcji, bez YouTube. |
| Dezaktywacja subskrypcji | ✅ Zaliczony (52,7 s) | Stan nieaktywny jest zapisywany na serwerze (w bazie jest data `end_date`). Po ponownym zalogowaniu subskrypcja jest nieaktywna, a jej cena zablokowana w edycji. |

**Ograniczenie:** formularza rejestracji nie da się wypełnić automatem, dlatego konto testowe rejestruje sama aplikacja w trybie testowym, bez wpisywania danych w formularz. Pola hasła w rejestracji mają `.textContentType(.newPassword)`. iOS włącza dla nich automatyczne silne hasło, a ono gubi znaki wpisywane przez XCUITest (z 8 znaków zostaje 1). W trybie logowania, z typem `.password`, wpisywanie działa poprawnie.

Sprawdziłem to porównaniem: po chwilowej zmianie typu pola na `.password` (cofniętej po próbie) automat wpisywał całe hasło. To ograniczenie automatyzacji, a nie błąd aplikacji, bo człowiek wpisuje hasło normalnie.

---

## 4. Testy wydajnościowe

Każdy pomiar to 5 powtórzeń w XCTest `measure` na iPhonie 15 Pro Max, w kompilacji Debug.

| Test | Wynik | Wniosek |
|---|---|---|
| Czas uruchomienia aplikacji (`XCTApplicationLaunchMetric`, zimny start) | ✅ Zaliczony: średnio **0,563 s** (0,551–0,576 s, odchylenie 2,0%) | Start jest szybki, wyraźnie poniżej 1 s, a wyniki są stabilne. Pierwsze uruchomienie po instalacji jest wolniejsze: w przebiegu rozgrzewkowym średnia wyniosła 0,917 s. Pomiar nie obejmuje animacji startowej, która w trybie testowym jest wyłączona. |
| Obliczenia statystyk: 200 subskrypcji, każda z 4 okresami cenowymi | ✅ Zaliczony: średnio **27 ms** (odchylenie 1,1%) | Wykres z 6 miesięcy, kalendarz miesiąca, sumy i lista najbliższych płatności liczą się w 27 ms, mimo że nic nie jest zapamiętywane. Przy typowej liczbie subskrypcji (10–20) to ułamek milisekundy, więc cache nie jest potrzebny. |
| Zapis i odczyt JSON: 1000 subskrypcji z historią | ✅ Zaliczony: średnio **21 ms**, szczyt pamięci **48 MB** | Kodowanie i dekodowanie całej listy, tak jak przy zapisie w `UserDefaults` i synchronizacji, jest szybkie i stabilne (odchylenie 1,7%). Wysyłanie całej listy przy każdej zmianie nie jest problemem wydajnościowym. |

---

## Wykryte błędy

### Błąd nr 1: po ponownej aktywacji „najbliższa płatność” może wskazywać płatność z zakończonego okresu

- **Wykrył go test:** jednostkowy „Aktywacja w dniu, w którym była już płatność: najbliższa jest pierwsza z nowego okresu”.
- **Odtworzenie:**
  1. Subskrypcja ma płatność 15.03 o 9:00.
  2. O 10:00 tego dnia użytkownik ją dezaktywuje.
  3. Następnie aktywuje ją ponownie z pierwszą płatnością 25.03.
- **Oczekiwane:** najbliższa płatność to 25.03.
- **Otrzymane:** najbliższa płatność to 15.03, 9:00. Na ekranie głównym pojawia się „Następna płatność: Dziś”, choć ta płatność już się odbyła i należała do zakończonego okresu.
- **Przyczyna:** `Subscription.nextPayment()` liczy płatności od północy bieżącego dnia (`startOfDay`) we wszystkich okresach historii i sprawdza tylko, czy subskrypcja jest teraz aktywna.
- **Waga:** niska. Przypadek występuje tylko w dniu płatności, ale może mylić użytkownika, bo dotyczy ekranu głównego i listy najbliższych płatności.
- **Gdzie:** `subbi/Models/Models.swift`, `Subscription.nextPayment(after:)`.

### Uwaga: błąd wykryty wcześniej, nieobjęty obecnymi testami

Poprzednia wersja raportu opisywała drugi błąd, wykryty przez usunięty już test integracyjny z prawdziwym backendem. `APIClient` koduje daty jako `.iso8601`, co ucina milisekundy. Przez to telefon, który wysłał zmianę (np. dezaktywację), ma do najbliższego odświeżenia daty różniące się od serwera o ułamek sekundy.

Błąd nie został poprawiony (`subbi/Stores/APIClient.swift`, statyczny `encoder`), ale obecny zestaw testów go nie sprawdza.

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
- **Baza backendu:**
  - Opisany przebieg testów E2E korzystał z bazy deweloperskiej `subbi-backend/data/subbi.db`, do której wcześniej zastosowałem oczekujące migracje.
  - Obecnie schemat i skrypt wskazują serwer używany normalnie przez aplikację (`https://subbi-backend.onrender.com`), więc konta testowe powstają w jego bazie.
  - Każdy test zakłada w niej nowe konto `e2e-<losowy kod>@subbi.test`, które zostaje w bazie, podobnie jak konta `it-*@subbi.test` z poprzedniej wersji testów.
- **Jak uruchomić testy:**
  - **Wszystko bez E2E:** ⌘U w Xcode albo `xcodebuild test … -only-testing:subbiTests`. Gdy backend nie działa, testy E2E są pomijane z komunikatem „backend nie odpowiada”.
  - **E2E w Xcode:**
    1. Kliknij ◇ przy `EndToEndTests`.

    Adres serwera (`https://subbi-backend.onrender.com`) jest już ustawiony we wspólnym schemacie (Edit Scheme → Test → Arguments), a konta zakładają się same. Uśpiony serwer budzi się przed pierwszym testem (do ~1 min). Lokalny backend wymaga zmiany adresu w schemacie na `http://<nazwa Maca>.local:3000` i uruchomienia `npm run dev`.
  - **E2E jednym poleceniem:** `tools/e2e.sh`, albo `tools/e2e.sh testE2EAddSubscription` dla jednego testu. Skrypt:
    - sam znajduje podłączonego iPhone'a;
    - budzi serwer; przy adresie lokalnym (`SUBBI_E2E_SERVER=http://…:3000 tools/e2e.sh`) sam uruchamia backend i zatrzymuje go po testach;
    - wypisuje wynik każdego testu.
