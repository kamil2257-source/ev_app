# EV app iOS 1.22.1 — poprawka zasłoniętego przycisku dodawania

W przesłanym logu 1.7.0 przeszły 4 z 5 testów UI. Pozostał test tworzenia kosztorysu przez górny przycisk. Drzewo ekranu wykazało, że środek tego przycisku (364, 84) leżał wewnątrz przełącznika Praca. Nagłówek w safeAreaInset na TabView nachodził na pasek zagnieżdżonego NavigationStack.

Nagłówek Dom/Praca i zawartość zakładek są teraz dwoma oddzielnymi elementami pionowego układu. Nagłówek zajmuje własne miejsce nad nawigacją. Test przed kliknięciem obu przycisków kosztorysu sprawdza również, czy ich prostokąty nie przecinają się z przełącznikami modułu, a następnie nadal wymaga otwarcia formularza i zapisu kosztorysu.

Podmień cały projekt, również App.swift, Shared, UITests i .github, sprawdź VERSION = 1.22.1 i uruchom NOWE zadanie Actions. Ponowienie starego zadania nie użyje nowego kodu. Pobierz aplikację z artefaktu EV app iOS 1.22.1 po zielonym wyniku; „testy” to raporty, nie IPA.

Nie uruchomiono tutaj nowej kompilacji ani testów symulatora. To poprawiony projekt do zbudowania, nie gotowe IPA. Windows pozostaje w wersji 1.6.0. Funkcja adresacji IP z 1.7.0 i wszystkie poprzednie poprawki są zachowane.

---

# EV app iOS 1.22.1 — adresacja IP zadania

Praca → dodaj/edytuj Zadanie → Sieć na budowie → Adresacja IP → Dodaj urządzenie. Wpisz nazwę i IP oraz opcjonalnie maskę/prefiks, bramę i opis. Możesz dodać wiele urządzeń. Wróć i naciśnij Zapisz w głównym formularzu zadania. Anulowanie zadania odrzuca także niezapisane zmiany adresacji.

W szczegółach zapisanego zadania pojawia się sekcja Adresacja IP i przycisk Udostępnij adresację IP. Systemowe menu pozwala wybrać Wiadomości, Mail, WhatsApp i inne dostępne aplikacje. Udostępniane jest zestawienie urządzeń z tytułem zadania i nazwą przypisanego obiektu; pozostałe notatki zadania nie są dołączane.

Adresacja jest częścią czytelnej dokumentacji w notatkach zadania. Dzięki temu korzysta z istniejącej synchronizacji, kopii i raportów PDF; starsza wersja Windows widzi ją w treści notatek i zachowuje przy synchronizacji. Osobnego edytora adresacji w Windows ta poprawka nie dodaje. Nazwy i IP niepustych pozycji są wymagane; pola adresowe są tekstowe, bez diagnostyki sieci i potwierdzania poprawności konfiguracji.

Podmień cały projekt, w tym nowe Shared/IPAddressPlan.swift i ELEKTROVOLT/IPAddressPlanEditor.swift oraz workflow .github. Sprawdź VERSION = 1.22.1 i uruchom nowe Actions. Można też skorzystać z dołączonego skryptu Windows AKTUALIZUJ_I_ZBUDUJ_iOS.cmd.

To projekt do zbudowania, nie gotowe IPA. W tej sesji nie uruchomiono Xcode ani nowych testów Swift/UI. Testy modelu w Actions rozszerzono o zapis/odczyt adresacji, IPv4/IPv6 jako tekst, usunięcie adresacji bez utraty notatek, niepoprawny ręczny blok, kopię danych oraz wykluczanie prywatnych notatek z udostępnianego zestawienia. Poprzednie poprawki 1.6.x są zachowane, a ich wynik natywny nadal wymaga potwierdzenia w Actions.

Po zielonym wyniku pobierz artefakt EV app iOS 1.22.1, rozpakuj i zainstaluj IPA przez Sideloadly tym samym kontem i identyfikatorem. Nie usuwaj obecnej aplikacji. Windows nadal ma wersję 1.6.0. Nie zmieniono serwera ani uprawnień widżetu.
