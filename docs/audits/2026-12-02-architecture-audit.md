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
Najważniejsze otwarte kwestie (do decyzji właściciela): nieużywane runtime'owo Action Cable / Solid Cable / Solid Cache
oraz limity długości pól egzekwowane tylko w Ruby.

## 2. Metryki przed/po

Wszystkie wartości **zmierzone**, chyba że zaznaczono inaczej. Czasy ścienne mierzone naprzemiennie A/B (main ↔ gałąź) w tych
samych warunkach; load average maszyny 22–46 (inne sesje), więc czasy różnią się między seriami do 2×. Rozstrzygają metryki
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
| `4f2764b` chore | Usunięto `config/initializers/cors.rb` (w całości zakomentowany, konfigurował nieobecny gem `rack-cors` i sugerował obsługę CORS, której nie ma), zakomentowane gemy (jbuilder — sprzeczny z ADR 7, bcrypt, rack-cors, edge Rails) i `.keep` w niepustych katalogach. | Zero zmian zachowania, `bin/ci` zielony. | Tak. |
| `4aa485a` perf | `GET /books/:sn` wczytywał aktywne wypożyczenie dwa razy (preload `current_borrowing` i całej historii). Serializer bierze je z wczytanej historii (najwyżej jedno aktywne na książkę — partial unique index). Spec ogranicza liczbę zapytań do 3. | SQL 4 → 3, identyczny JSON, alokacje nie wyższe. | Tak: 3 zapytania, −7,4% alokacji, JSON identyczny; czas — brak mierzalnej różnicy. |
| `267a42f` fix | Przypomnienie jest doręczane osobnym jobem, który ładuje wypożyczenie przez GlobalID. Jeśli książkę zwrócono i usunięto przed doręczeniem, job kończył się `ActiveJob::DeserializationError` (nieudany job + raport błędu). Usunięte wypożyczenie oznacza zwróconą książkę, więc mailer — zgodnie z udokumentowaną regułą — nic nie wysyła (`rescue_from` w mailerze; Rails kieruje tam błędy deserializacji joba doręczenia). Inne przyczyny (np. utrata połączenia z bazą) nadal kończą job błędem. | Test odtwarzający błąd czerwony przed, zielony po; inne błędy nadal propagowane. | Tak (2 nowe testy). `docs/ARCHITECTURE.md` zaktualizowany. |

## 4. Cofnięte zmiany

- **`6e53296` refactor → cofnięty w commicie fix (po review PR #6).** `ReturnBook` pobierał aktywne wypożyczenie przez
  `Book#current_borrowing` zamiast `borrowings.active.first`, dla spójności z asocjacją. Specs przechodziły, ale has_one
  cache'uje wynik na przekazanej instancji: po zwrocie `book.current_borrowing` wskazywał zwrócone wypożyczenie, więc
  `BookSerializer.new(book)` dawał `status: "borrowed"` (na `main`: `nil` i `"available"`). Przez HTTP nieosiągalne, ale to
  zmiana zachowania w refaktorze i pułapka dla następnego wywołującego. Cofnięcie przywraca kod z `main`; zostają dwa testy:
  odczyt pod blokadą i książka bez zbuforowanego wypożyczenia po zwrocie (ten ostatni pada na `6e53296`).
  Wniosek: `borrowings.active.first` (świeże zapytanie, bez cache) jest tu świadomym wyborem, nie duplikacją — patrz F2.

Pozostałe zmiany spełniły kryterium; czasowej poprawy nie deklaruję (w granicach szumu).

## 5. Znaleziska i decyzje

| ID | Lokalizacja | Problem | Dowód | Wpływ | Ryzyko zmiany | Koszt | Decyzja |
|---|---|---|---|---|---|---|---|
| F1 | `config/initializers/cors.rb`, `Gemfile` | Zakomentowany kod, gem spoza bundla | grep, `bundle check` | Szum, mylący sygnał | Brak | S | ZMIENIAM (`4f2764b`) |
| F2 | `ReturnBook`, `Book` | Aktywne wypożyczenie wyrażone na 3 sposoby | grep | Spójność | Średnie: cache asocjacji | S | ZOSTAWIAM — zmiana cofnięta (§4, §6) |
| F3 | `BooksController#show`, `BookSerializer` | Podwójne wczytanie aktywnego wypożyczenia | log SQL: 4 zapytania | −1 zapytanie na hot path | Niskie | S | ZMIENIAM (`4aa485a`) |
| F4 | `BorrowingReminderMailer` | Nieudany job dla wypożyczenia usuniętego z książką | reprodukcja + test | Fałszywy alarm, wpis w failed jobs | Niskie | S | ZMIENIAM (`267a42f`) |
| R1 | `config/application.rb`, `Gemfile`, `config/database.yml`, `cable.yml`, `production.rb` | Action Cable, Solid Cable i Solid Cache ładowane, ale nieużywane | brak `app/channels`, zero użyć `Rails.cache`/`ActionCable` | 2 zbędne bazy w produkcji, 2 gemy runtime, większa powierzchnia | Średnie (konfiguracja produkcyjna, odwraca ADR 13) | S | REKOMENDUJĘ |
| R2 | `books`, `readers` | Limit 255 znaków i niepustość `title`/`author`/`name`/`email` tylko w Ruby (`AGENTS.md`: każdy inwariant z ograniczeniem w bazie) | `db/schema.rb` | Dane z pominięciem walidacji mogą je naruszyć | Średnie (migracja) | S | REKOMENDUJĘ |
| R3 | `Book.search` | `ILIKE '%q%'` bez indeksu trygramowego | lista z `status` i `q` 2–2,6× wolniejsza od listy bez filtrów (2000 książek) | Rośnie liniowo z katalogiem | Średnie (migracja, rozszerzenie `pg_trgm`) | S | REKOMENDUJĘ przy większym katalogu (już w README) |
| F5 | `SendDueDateRemindersJob` | Claim per wypożyczenie: 2 + N zapytań | 70 przypomnień ≈ 50–100 ms, raz na godzinę | Pomijalny | Średnie | M | ZOSTAWIAM (§6) |
| F6 | `BorrowBook`, `ReturnBook`, `destroy_unless_borrowed!` | Książka czytana dwa razy (`find_by!`, potem `FOR UPDATE`) | log SQL | 1 tanie zapytanie PK | Średnie | M | ZOSTAWIAM (§6) |
| F7 | `BooksController`, `BookSerializer` | Słownik statusów `available`/`borrowed` w dwóch miejscach | kod | Niski | Niskie | S | ZOSTAWIAM (§6) |
| F8 | `app/errors` | Domyślne `status`/`code`/komunikat nieużywane przez podklasy | grep | Brak | Niskie | S | ZOSTAWIAM (§6) |
| F9 | `Book#borrowed?` | `EXISTS` zamiast asocjacji `current_borrowing` | kod | Brak | Niskie | S | ZOSTAWIAM (§6) |

### Rekomendacje niewdrożone — szczegóły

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
- Review PR #6 (worker `library-management-api-3`): A/B JSON i SQL potwierdzone; jedno znalezisko (S1) naprawione cofnięciem `6e53296`.
- Niezweryfikowane: obraz produkcyjny (`RAILS_ENV=production`) — zmiany nie dotykają konfiguracji produkcyjnej ani Dockerfile.

## 8. Ryzyka i ograniczenia

- Pomiary czasu wykonano na współdzielonej, mocno obciążonej maszynie; wnioski wydajnościowe opierają się na liczbie
  zapytań i alokacjach, nie na czasie.
- Poprawka F4 rozpoznaje usunięte wypożyczenie po `ActiveRecord::RecordNotFound` jako przyczynie błędu deserializacji —
  zachowanie Active Job od lat stabilne, pokryte testem.
- `BookSerializer` z `history: true` wymaga wczytanej historii (udokumentowane w komentarzu klasy); serializacja bez preloadu
  działałaby poprawnie, ale z dodatkowymi zapytaniami — pilnuje tego spec limitu zapytań.
