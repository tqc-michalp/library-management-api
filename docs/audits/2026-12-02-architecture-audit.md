# Audyt architektury i jakości kodu — 2026-12-02

Zakres: cały kod (`app/`, `lib/`, `config/`, `db/`, `spec/`) w stanie `origin/main` `e5d9340`. Projekt nie ma UI, więc punkty
dotyczące frontendu, bundla i dostępności nie dotyczą; rolę UX_CONTRACT pełni `docs/API.md` (mapa dokumentów w `AGENTS.md`).
Raport opisuje stan z dnia audytu; o bieżącym zachowaniu rozstrzygają dokumenty z mapy w `AGENTS.md`.

## 1. Podsumowanie

Projekt jest w dobrym stanie: cienkie warstwy zgodne z ADR, inwarianty podwójnie egzekwowane (model + baza), stała liczba
zapytań na endpointach, brak N+1, brak martwych metod. Zostały trzy małe, udowodnione zmiany: usunięcie martwego
boilerplate'u, −1 zapytanie SQL na `GET /books/:serial_number` oraz poprawka błędu: przypomnienie zakolejkowane dla książki
zwróconej i usuniętej kończyło się nieudanym jobem zamiast niczego nie wysyłać. Czwartą (ujednolicenie pobierania aktywnego
wypożyczenia) cofnięto po review — zostawiała nieaktualny cache asocjacji (§4).
Trzy rekomendacje (nieużywane Action Cable / Solid Cable / Solid Cache, limity pól tekstowych tylko w Ruby, wyszukiwanie
bez indeksu trygramowego) właściciel zatwierdził; wdrożono je w PR #7 (§9).

## 2. Metryki przed/po

Wszystkie wartości **zmierzone**, chyba że zaznaczono inaczej. Czasy ścienne mierzone naprzemiennie A/B (main ↔ gałąź) w tych
samych warunkach; load average maszyny 22–46 (inne procesy na współdzielonej maszynie), więc czasy różnią się między seriami do 2×. Rozstrzygają metryki
deterministyczne: liczba zapytań SQL i alokacje obiektów na operację.

| Metryka | Przed (`main`) | Po (gałąź) | Wniosek |
|---|---|---|---|
| RSpec | 105 pass / 0 fail | 109 pass / 0 fail | +4 testy (2 dla `ReturnBook`, 2 dla poprawki mailera) |
| Czas RSpec (5× A/B, mediana „Finished in”) | 3,21 s | 3,27 s | brak mierzalnej różnicy |
| `bin/ci` (rubocop, bundler-audit, brakeman, rspec, OpenAPI) | zielony | zielony | — |
| Build obrazu (`--no-cache`) | 36,5 s, 436 MB | 62,4 s, 436 MB | czas nieporównywalny (inne obciążenie); Dockerfile i lockfile bez zmian |
| Pliki `app/` + `lib/` / LOC (bez pustych i komentarzy) | 34 / 429 | 34 / 434 | +5 LOC: obsługa błędu w mailerze (+4), metoda w serializerze (+1) |
| Pliki konfiguracji / zakomentowane gemy | — | −1 plik (`cors.rb`), −4 wpisy | martwy kod |
| Zależności (Gemfile / lockfile) | 18 / 127 | 18 / 127 | bez zmian (usunięcie → rekomendacja R1) |
| SQL: `GET /books/:sn` (30 wypożyczeń w historii) | 4 | **3** | −25% zapytań |
| Alokacje: `GET /books/:sn` | 4535 | **4198** | −7,4% |
| Czas: `GET /books/:sn`, mediana 3 serii [ms] | 1,6 / 3,7 / 2,2 | 2,6 / 2,1 / 3,2 | brak mierzalnej różnicy (szum > efekt) |
| SQL: `GET /books`, `?status&q`, `GET /readers/:card` | 4 / 4 / 3 | 4 / 4 / 3 | bez zmian |
| SQL: `POST borrow` / `POST return` | 5 / 5 | 5 / 5 | bez zmian (`ReturnBook` jak na `main`, §4) |
| `SendDueDateRemindersJob` (70 należnych) | 2 + N SQL, 23 024 alokacji, ~50–100 ms | bez zmian | — |

Metoda pomiaru (skrypty poza repo): `Rack::MockRequest` na pełnym stosie middleware, `RAILS_ENV=test` z eager loadingiem,
osobna baza; 2000 książek, 500 czytelników, ~12 800 wypożyczeń; rozgrzewka 100 żądań, 9 rund × 150 iteracji, mediana i
min/max rund. Zapytania liczone jak w `spec/support/query_counter.rb`. Zgodność odpowiedzi: JSON siedmiu endpointów odczytu
porównany bajt po bajcie między `main` a gałęzią — identyczny.

## 3. Wprowadzone zmiany

| Commit | Co i dlaczego | Oczekiwany rezultat | Osiągnięty |
|---|---|---|---|
| `8d10d0f` chore | Usunięto `config/initializers/cors.rb` (w całości zakomentowany, konfigurował nieobecny gem `rack-cors` i sugerował obsługę CORS, której nie ma), zakomentowane gemy (jbuilder — sprzeczny z ADR 7, bcrypt, rack-cors, edge Rails) i `.keep` w niepustych katalogach. | Zero zmian zachowania, `bin/ci` zielony. | Tak. |
| `571c76c` perf | `GET /books/:sn` wczytywał aktywne wypożyczenie dwa razy (preload `current_borrowing` i całej historii). Serializer bierze je z wczytanej historii (najwyżej jedno aktywne na książkę — partial unique index). Spec ogranicza liczbę zapytań do 3. | SQL 4 → 3, identyczny JSON, alokacje nie wyższe. | Tak: 3 zapytania, −7,4% alokacji, JSON identyczny; czas — brak mierzalnej różnicy. |
| `5b90d09` fix | Przypomnienie jest doręczane osobnym jobem, który ładuje wypożyczenie przez GlobalID. Jeśli książkę zwrócono i usunięto przed doręczeniem, job kończył się `ActiveJob::DeserializationError` (nieudany job + raport błędu). Usunięte wypożyczenie oznacza zwróconą książkę, więc mailer — zgodnie z udokumentowaną regułą — nic nie wysyła (`rescue_from` w mailerze; Rails kieruje tam błędy deserializacji joba doręczenia). Inne przyczyny (np. utrata połączenia z bazą) nadal kończą job błędem. | Test odtwarzający błąd czerwony przed, zielony po; inne błędy nadal propagowane. | Tak (2 nowe testy). `docs/ARCHITECTURE.md` zaktualizowany. |

## 4. Cofnięte zmiany

- **`384b701` refactor → cofnięty w `3d36fc4` (fix, po review PR #6).** `ReturnBook` pobierał aktywne wypożyczenie przez
  `Book#current_borrowing` zamiast `borrowings.active.first`, dla spójności z asocjacją. Specs przechodziły, ale has_one
  cache'uje wynik na przekazanej instancji: po zwrocie `book.current_borrowing` wskazywał zwrócone wypożyczenie, więc
  `BookSerializer.new(book)` dawał `status: "borrowed"` (na `main`: `nil` i `"available"`). Przez HTTP nieosiągalne, ale to
  zmiana zachowania w refaktorze i pułapka dla następnego wywołującego. Cofnięcie przywraca kod z `main`; zostają dwa testy:
  odczyt pod blokadą i książka bez zbuforowanego wypożyczenia po zwrocie (ten ostatni pada na `384b701`).
  Wniosek: `borrowings.active.first` (świeże zapytanie, bez cache) jest tu świadomym wyborem, nie duplikacją — patrz F2.

Pozostałe zmiany spełniły kryterium; czasowej poprawy nie deklaruję (w granicach szumu).

## 5. Znaleziska i decyzje

| ID | Lokalizacja | Problem | Dowód | Wpływ | Ryzyko zmiany | Koszt | Decyzja |
|---|---|---|---|---|---|---|---|
| F1 | `config/initializers/cors.rb`, `Gemfile` | Zakomentowany kod, gem spoza bundla | grep, `bundle check` | Szum, mylący sygnał | Brak | S | ZMIENIAM (`8d10d0f`) |
| F2 | `ReturnBook`, `Book` | Aktywne wypożyczenie wyrażone na 3 sposoby | grep | Spójność | Średnie: cache asocjacji | S | ZOSTAWIAM — zmiana cofnięta (§4, §6) |
| F3 | `BooksController#show`, `BookSerializer` | Podwójne wczytanie aktywnego wypożyczenia | log SQL: 4 zapytania | −1 zapytanie na hot path | Niskie | S | ZMIENIAM (`571c76c`) |
| F4 | `BorrowingReminderMailer` | Nieudany job dla wypożyczenia usuniętego z książką | reprodukcja + test | Fałszywy alarm, wpis w failed jobs | Niskie | S | ZMIENIAM (`5b90d09`) |
| R1 | `config/application.rb`, `Gemfile`, `config/database.yml`, `cable.yml`, `production.rb` | Action Cable, Solid Cable i Solid Cache ładowane, ale nieużywane | brak `app/channels`, zero użyć `Rails.cache`/`ActionCable` | 2 zbędne bazy w produkcji, 2 gemy runtime, większa powierzchnia | Średnie (konfiguracja produkcyjna, odwraca ADR 13) | S | WDROŻONE w PR #7 (ADR 23, §9) |
| R2 | `books`, `readers` | Limit 255 znaków i niepustość `title`/`author`/`name`/`email` tylko w Ruby (`AGENTS.md`: każdy inwariant z ograniczeniem w bazie) | `db/schema.rb` | Dane z pominięciem walidacji mogą je naruszyć | Średnie (migracja) | S | WDROŻONE w PR #7 (ADR 24, §9) |
| R3 | `Book.search` | `ILIKE '%q%'` bez indeksu trygramowego | lista z `status` i `q` 2–2,6× wolniejsza od listy bez filtrów (2000 książek) | Rośnie liniowo z katalogiem | Średnie (migracja, rozszerzenie `pg_trgm`) | S | WDROŻONE w PR #7 (ADR 25, §9) |
| F5 | `SendDueDateRemindersJob` | Claim per wypożyczenie: 2 + N zapytań | 70 przypomnień ≈ 50–100 ms, raz na godzinę | Pomijalny | Średnie | M | ZOSTAWIAM (§6) |
| F6 | `BorrowBook`, `ReturnBook`, `destroy_unless_borrowed!` | Książka czytana dwa razy (`find_by!`, potem `FOR UPDATE`) | log SQL | 1 tanie zapytanie PK | Średnie | M | ZOSTAWIAM (§6) |
| F7 | `BooksController`, `BookSerializer` | Słownik statusów `available`/`borrowed` w dwóch miejscach | kod | Niski | Niskie | S | ZOSTAWIAM (§6) |
| F8 | `app/errors` | Domyślne `status`/`code`/komunikat nieużywane przez podklasy | grep | Brak | Niskie | S | ZOSTAWIAM (§6) |
| F9 | `Book#borrowed?` | `EXISTS` zamiast asocjacji `current_borrowing` | kod | Brak | Niskie | S | ZOSTAWIAM (§6) |

### Rekomendacje — szczegóły (stan z audytu; wdrożenie: §9)

- **R1. Usunąć Action Cable, Solid Cable i Solid Cache.** Usunąć `require "action_cable/engine"`, gemy `solid_cable` i
  `solid_cache`, `config/cable.yml`, `config/cache.yml`, `db/cable_schema.rb`, `db/cache_schema.rb`, bazy `cable`/`cache` z
  `database.yml` (produkcja) i ustawić `cache_store` na `:null_store` lub `:memory_store`. Korzyść: dwie bazy i dwa gemy
  mniej, prostszy obraz i konfiguracja. Ryzyko: niskie technicznie, ale zmienia konfigurację produkcyjną i decyzję z ADR 13
  (nowy ADR). Koszt: ok. 1 h z weryfikacją obrazu produkcyjnego. Wymaga: zgody właściciela.
- **R2. Ograniczenia w bazie dla długości i niepustości pól tekstowych.** Migracja z `CHECK (char_length(title) <= 255 AND
  btrim(title) <> '')` itd. (najpierw weryfikacja istniejących danych). Korzyść: zgodność z regułą `AGENTS.md`, ochrona
  przed zapisami omijającymi walidacje. Ryzyko: migracja na istniejących danych. Koszt: ok. 1 h ze specami modeli.
  Wymaga: zgody (migracja).
- **R3. Indeks `pg_trgm` (GIN) na `title`/`author`**, gdy katalog urośnie — dopiero z pomiarem na realnym wolumenie.

## 6. Świadomie pozostawione

- **Claim przypomnień per wiersz (F5).** Jeden `UPDATE … RETURNING` dla wszystkich zmniejszyłby liczbę zapytań, ale przy
  błędzie kolejkowania trzeba by zwalniać wiele claimów naraz. Przy dziesiątkach przypomnień na dobę (zmierzone: 70 w
  ok. 50–100 ms) zysk nie uzasadnia złożoności.
- **Podwójny odczyt książki w operacjach (F6).** Ponowny odczyt `FOR UPDATE` jest wymagany dla poprawności (stan mógł się
  zmienić). Połączenie go z `find_by!` przeniosłoby obsługę 404 do operacji i zmieniło ich kontrakt (rekordy → klucze).
- **Statusy w kontrolerze i serializerze (F7).** Dwa bliskie, jawne miejsca; scalenie wymagałoby `public_send` na danych
  wejściowych albo dodatkowej warstwy mapowania. Kontrakt (enum) i tak pilnuje schemat w `spec/swagger_helper.rb`.
- **Wartości domyślne `ApplicationError` (F8)** — siatka bezpieczeństwa: podklasa bez deklaracji nadal da poprawną kopertę błędu.
- **`Book#borrowed?` przez `EXISTS` (F9) i `borrowings.active.first` w `ReturnBook` (F2)** — zawsze świeże zapytanie pod
  blokadą, bez cache'owania na przekazanej instancji; `current_borrowing` (has_one) służy do preloadu przy odczycie.
- **Identyczne formaty `serial_number` i `card_number`** — podobieństwo przypadkowe: różne identyfikatory biznesowe, które
  mogą się rozejść.
- **Konwencja `"#{kind}_reminder_sent_at"` + `public_send(kind)` w jobie** — jedna konwencja w jednej klasie, pokryta testami;
  jawna tabela mapowań byłaby drugim miejscem do aktualizacji.
- **Błędy domenowe deklarują status HTTP** — świadomy kompromis z ADR 6 (jedno źródło prawdy dla kodu i statusu).
- **Lambda w `config.exceptions_app`** — opóźnia rozwiązanie stałej do momentu, gdy autoloading jest gotowy.
- **`Reader has_many :borrowings, dependent: :restrict_with_exception`** — nieużywane w kodzie aplikacji, ale chroni inwariant
  „czytelników się nie usuwa, historia zostaje” (wspiera go klucz obcy).
- **Fałszywe alarmy `debride`** (akcje kontrolerów z routingu, callbacki po symbolu, akcje mailera przez `public_send`,
  `perform`) — zweryfikowane ręcznie, wszystkie używane.

## 7. Weryfikacja

- `bin/ci` na gałęzi: zielony (rubocop 0 offenses, bundler-audit i brakeman bez ostrzeżeń, 109/109 testów, OpenAPI aktualne —
  kontrakt HTTP bez zmian).
- RSpec 5× A/B naprzemiennie z `main`: wszystkie przebiegi zielone, brak testów niestabilnych.
- `docker compose build --no-cache` + `up` od zera + smoke curl z README (lista, filtr, szczegóły, dodanie, wypożyczenie,
  409 przy usuwaniu, zwrot, 204, czytelnicy, 404, OpenAPI): wszystkie statusy jak w baseline; `reminders:send` wysyła 1 + 1
  przypomnienie, drugie uruchomienie 0 + 0; w logach tylko oczekiwane błędy (obsłużony 409, 404 dla `/nope`). Potem `down -v`.
- Testy zmienione: tylko dodane (1 asercja limitu zapytań i 4 przykłady); żaden istniejący test nie został osłabiony.
- Niezależny review PR #6 (osobna sesja agenta): A/B JSON i SQL potwierdzone; jedno znalezisko (S1) naprawione cofnięciem
  `384b701` w `3d36fc4`.
- Niezweryfikowane: obraz produkcyjny (`RAILS_ENV=production`) — zmiany nie dotykają konfiguracji produkcyjnej ani Dockerfile.

## 8. Ryzyka i ograniczenia

- Pomiary czasu wykonano na współdzielonej, mocno obciążonej maszynie; wnioski wydajnościowe opierają się na liczbie
  zapytań i alokacjach, nie na czasie.
- Poprawka F4 rozpoznaje usunięte wypożyczenie po `ActiveRecord::RecordNotFound` jako przyczynie błędu deserializacji —
  zachowanie Active Job od lat stabilne, pokryte testem.
- `BookSerializer` z `history: true` wymaga wczytanej historii (udokumentowane w komentarzu klasy); serializacja bez preloadu
  działałaby poprawnie, ale z dodatkowymi zapytaniami — pilnuje tego spec limitu zapytań.

## 9. Wdrożenie rekomendacji (za zgodą właściciela)

PR #7 (zależny od PR #6), commity: R1 `b806d30` `refactor: drop unused Action Cable, Solid Cable and Solid Cache`,
R2 `f4fc832` `feat: enforce text field limits with database constraints`, R3 `c111ae5` `perf: index book search with
pg_trgm`. Każdy commit sprawdzony osobno
(109 / 121 / 122 testów). Oczekiwane rezultaty zapisano przed zmianami. Wszystkie wartości są **zmierzone**.

**R1 — bez Action Cable / Solid Cable / Solid Cache (ADR 23).** Usunięto: require, oba gemy, `cable.yml`, `cache.yml`,
`db/cable_schema.rb`, `db/cache_schema.rb`, bazy `cache`/`cable` z `database.yml` i przełącznik `dev:cache`. `Rails.cache` to
`:null_store`, ustawiony raz w `application.rb` (wcześniej trzy różne wartości w trzech środowiskach), bo nic go nie używa.

| Metryka (obraz produkcyjny, domyślny build) | Przed | Po |
|---|---|---|
| Gemy w lockfile | 127 | 125 — `actioncable` zostaje jako zależność gemu `rails`, ale nie jest ładowany |
| Bazy tworzone przez `db:prepare` | primary, queue, cache, cable | primary, queue |
| Rozmiar obrazu | 435,58 MB | 435,34 MB |
| Pliki ładowane przy starcie (eager load) | 2029 | 1948 (−4%) |
| Boot `rails runner`, mediany 3 naprzemiennych serii | 707 / 712 / 861 ms | 679 / 810 / 828 ms — brak mierzalnej różnicy |
| Restart → `/up` 200, mediany | 1405 / 1398 / 1717 ms | 1293 / 1529 / 1612 ms — brak mierzalnej różnicy |

Weryfikacja: `/up` 200, eager load OK, `Rails.cache` = `NullStore`, 0 błędów w logu.

**R2 — CHECK dla pól tekstowych (ADR 24).** `btrim(…) <> ''` i `char_length(…) <= 255` dla `title`, `author`, `name`,
`email`. Limit ma jednego właściciela: `ApplicationRecord::MAX_TEXT_LENGTH` (walidacje i schemat OpenAPI). Migracja ma
literał, a wspólny przykład w specach modeli sprawdza 255 i 256 znaków wielobajtowych w modelu **i** w bazie (+12 testów).

Zweryfikowano:
- Migracja na danych z naruszeniami zatrzymuje się z listą id (`books.title (ids: 11); readers.name (ids: 4)`) i nie
  zostawia żadnego ograniczenia.
- `db:rollback:primary` przywraca dokładnie poprzedni `schema.rb`, a ponowna migracja daje identyczny.
- Seedy przechodzą.
- `docs/openapi.yaml` bez zmian.

**R3 — `pg_trgm` + GIN `gin_trgm_ops` na `title` i `author` (ADR 25).** Dane: deterministyczny katalog z list słów
(tytuły 2–4 słowa, autorzy „Imię Nazwisko”); `lem` pasuje do 0,5% wierszy, `solaris` do 1,8%, `zajdel` do ~2,5%, `xyzzy` do
żadnego. Mierzone są oba zapytania endpointu: `COUNT(*)` oraz strona 25 posortowana po `serial_number`. Mediana 7 przebiegów
`EXPLAIN (ANALYZE, BUFFERS)`.

| 100 000 książek | COUNT przed | COUNT po | strona przed | strona po |
|---|---|---|---|---|
| `a` (1 znak) | 33,4 ms Seq Scan | 49,4 ms Seq Scan¹ | 0,03 ms Index Scan (serial) | 0,05 ms bez zmian |
| `le` (2 znaki) | 44,0 ms Seq Scan | 56,2 ms Seq Scan¹ | 0,07 ms | 0,11 ms bez zmian |
| `lem` | 46,4 ms Seq Scan, 1203 bufory | **0,58 ms** BitmapOr → Bitmap Index Scan, 395 buforów | 2,3 ms Index Scan (serial) | 2,9 ms bez zmian |
| `solaris` | 49,2 ms | **1,66 ms** BitmapOr | 0,72 ms | 0,91 ms bez zmian |
| `zajdel` | 49,3 ms | **4,64 ms** BitmapOr | 0,44 ms | 0,81 ms bez zmian |
| `xyzzy` (brak trafień) | 47,5 ms | **0,04 ms** BitmapOr | 45,5 ms Seq Scan + Sort | **0,06 ms** BitmapOr |

¹ Ten sam plan i te same bufory (1203) co przed zmianą — różnica czasu to szum obciążonej maszyny. Fraza krótsza niż 3 znaki
nie ma trygramu, więc indeks nie pomaga. To ograniczenie `pg_trgm`, opisane w README.

Przy 2 000 książek planer używa indeksów dla rzadkich fraz (`lem` 0,94 → 0,06 ms, `xyzzy` 0,92 → 0,05 ms). Dla częstszych
(`solaris`, `zajdel`) zostaje przy Seq Scan po 25 stronach — to poprawna decyzja kosztowa.

End to end (`GET /api/v1/books?q=…`, 100 000 książek, A/B na tych samych danych: z indeksami → rollback → ponownie):

| q | bez indeksów | z indeksami (2 serie) |
|---|---|---|
| `lem` | 50,2 ms | 4,5 / 3,9 ms |
| `solaris` | 51,4 ms | 3,6 / 2,9 ms |
| `xyzzy` | 92,2 ms | 0,9 / 0,8 ms |
| `a` | 33,9 ms | 34,5 / 32,2 ms (bez zmian) |

Rails 8.1 wysyła wzorzec `ILIKE` jako parametr wiązany (`$1`). Pomiar end to end przeszedł więc przez prepared statements
i potwierdza, że planer nadal wybiera indeksy.

Koszty:
- Insert 10 000 książek: 58,6–64,1 → 164,8–166,1 ms (~10 µs na wiersz).
- Indeksy przy 100 000 książek (tabela 9,6 MB): title 5,5 MB, author 3,7 MB.
- Budowa na 100 000 wierszy: < 1 s (cała migracja z bootem Rails 2,1 s). Indeksy powstają `CONCURRENTLY`, bez blokowania
  zapisów.

Spec modelu pilnuje, że `Book.search` może użyć obu indeksów; bez indeksów pada.

**Poprawki po review PR #7** (`0f33ad8`, `404cecc`):
- Migracja CHECK dodaje ograniczenia `NOT VALID` poza transakcją DDL i waliduje je osobno (`SHARE UPDATE EXCLUSIVE`).
  Sprawdzone lokalnie: gdy transakcja trzyma `VALIDATE CONSTRAINT`, równoległy `INSERT` przechodzi; gdy trzyma
  `ADD CONSTRAINT` (z `NOT VALID` lub bez), `INSERT` kończy się `lock_timeout`. Migrację można bezpiecznie uruchomić ponownie
  po częściowej awarii.
- Tytuł, autor lub imię złożone tylko ze znaków formatujących Unicode (np. U+200B) dawały 201; teraz 422 `can't be blank`.
  Znaki formatujące wewnątrz widocznego tekstu (emoji ZWJ, ZWNJ, znaczniki kierunku, flagi) zostają.

**Wspólna weryfikacja:**
- `bin/ci` zielony: 126 testów po poprawkach z review PR #7; 129 po porządkach przed wydaniem (2026-12-03, m.in. koperta
  JSON dla błędów zgłaszanych przez Pumę: +3 testy).
- Compose od zera (`--no-cache`) + smoke: 13 statusów zgodnych, w tym 422 dla tytułu z samych spacji; wyszukiwanie `q=lem`
  działa; przypomnienia 1 + 1, potem 0 + 0.
- Obraz produkcyjny z rolą bazy **bez superusera** (tylko `CREATEDB`): `db:prepare` tworzy primary + queue, włącza
  `citext pg_trgm`, zakłada 4 CHECK-i i 2 poprawne indeksy; `/up` 200. Rollback obu migracji i ponowna migracja z
  istniejącymi danymi także działają jako ta rola.
