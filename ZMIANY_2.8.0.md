# EV app 2.8.0

Wydanie oparte na 2.7.2. Nazwa, identyfikatory aplikacji i istniejące dane bez zmian.

## Zadania (Dom i Praca)
- Wiersz zadania: pole wykonania, nazwa i status (kolor + etykieta). Termin, notatki, checklista, zdjęcia i pliki są w szczegółach.
- Termin może mieć godzinę. Przypomnienie można ustawić **z wyprzedzeniem** (minuty lub godziny przed terminem) albo na konkretną godzinę.
- Udostępnianie zadania (arkusz systemowy) i osobny przycisk **Wyślij e-mailem**.
- Pozycje checklisty można odznaczać także po wykonaniu zadania.

## Ikony
- Nowa **Ikona uniwersalna** w osobnej grupie „Uniwersalne”, dostępna w Domu i w Pracy (419 ikon).

## Praca
- „Wyceny” (kosztorysy) jako osobny widok, „Historia prac”.
- Analiza i statystyki: wykresy wykonanych prac i **czasu pracy** z ostatnich 6 miesięcy (z rzeczywistych danych).

## Dom
- **Jadłospis**: śniadanie, obiad i kolacja na 5 dni (pon–pt) dla całej rodziny (1–12 osób), wskazówki przygotowania, składniki przeliczane na liczbę osób, do **3 wylosowanych zamienników** dla wybranego dania.
- **Wspólna lista zakupów**: składniki z jadłospisu (bez duplikatów przy ponownym dodaniu), własne pozycje, działy sklepu, udostępnianie. Synchronizuje się z Windows tym samym kontem.

## Wygląd i widżet
- Logo EV app w tle (znak wodny).
- Dotknięcie widżetu otwiera pełną listę zadań danej przestrzeni.

## Zgodność danych z Windows
- Termin/przypomnienie: `ev.deadlineTime`, `ev.reminderLeadMinutes`, `ev.reminderLeadUnit`.
- Jadłospis: wpis Dom/Notatka `ev.entity = homeMealPlan`, stały identyfikator tygodnia `4D45414C-0000-4000-8000-0000RRRRMMDD`.
- Lista zakupów: wpisy Dom/Notatka `ev.entity = homeShopping`, kupione = `done`.
- Katalog dań generowany z jednego źródła (`tools/meal_catalog.py`) dla obu platform.

# EV app 2.8.1
- Sejf: przy konflikcie sejfów (dwa sejfy utworzone osobno na Windows i iPhonie) aplikacja pokazuje wyjaśnienie i przycisk **Usuń sejf i utwórz nowy** (z potwierdzeniem). Usunięcie przechodzi na drugie urządzenie przez synchronizację.
- Ten sam przycisk jest w „Inne sposoby dostępu”, gdy nie pamiętasz hasła ani kodu odzyskiwania.
- Nowy sejf tworzy się na jednym urządzeniu, a na drugim odblokowuje się go tym samym hasłem po synchronizacji.

# EV app 2.9.0
- **Notatnik** (Dom i Praca): numerowana lista notatek (stałe numery w kolejności tworzenia), notatka z paskiem tytułu i kartką w linie na opis, wyszukiwanie, udostępnianie (Windows: e-mail, WhatsApp, kopiuj, TXT; iPhone: arkusz udostępniania i e-mail). Na iPhonie osobna zakładka; „Historia zadań” Domu przeniesiona do skrótów na Pulpicie.
- **Nowy wygląd** w oryginalnej palecie (granat, niebieski Domu, zielony Pracy): półprzezroczyste panele, pływające menu z grupami, przyciski-pigułki, miękki pierścień fokusu.
- **Pulpit**: pas główny z liczbą otwartych spraw, chipami „w 7 dni” i „po terminie”, pierścieniem postępu i przyciskami; panel „Dziś” z paskiem tygodnia i najbliższymi terminami.
