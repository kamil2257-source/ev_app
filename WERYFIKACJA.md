# EV app iOS 1.22.1 — przyczyna zarejestrowana w drzewie UI

Log użytkownika: Wklejony tekst(2).txt. Przeszły 4/5 testów w wersji 1.7.0: zadanie w kalendarzu, kosztorys z przycisku na liście, opis dnia, wersja/zakładki i przełączanie modułów. Nie przeszedł wyłącznie kosztorys z paska.

Współrzędne z logu: record-create-toolbar x=346 y=66 w=36 h=36; workspace-Praca x=229 y=75.3 w=157 h=40. Punkt środkowy toolbaru (364,84) wpada w obszar Pracy. Sprawdzono to liczbowo. Nie jest to błąd kompilatora ani limit oczekiwania na formularz; nakładają się rzeczywiste obszary kontrolek.

RootView przebudowano na VStack z osobnym workspaceHeader i workspaceTabs, bez safeAreaInset obejmującego TabView. Dodano do obu istniejących testów kosztorysu asercję braku przecięcia prostokątów przed rzeczywistym tapnięciem. Zachowano otwarcie formularza i zapis jako wymagania. Nie wyłączono testów i nie wprowadzono obejścia przez wymuszone współrzędne kliknięcia.

Porównano bajtowo z paczką 1.7.0: EditorView, Store, Models oraz oba pliki adresacji IP pozostały bez zmian. Lokalnie sprawdzono konfigurację, 6 testów metadanych paczki i ZIP. Nie są to testy natywnego interfejsu. Nowy wynik wymaga Actions, ponieważ lokalnie brak Xcode/SDK iOS. IPA nie zostało tutaj utworzone. Windows i serwer nie zmieniły się.

---

# EV app iOS 1.22.1 — adresacja IP

Dodano sekcję w edytorze zadania Praca, wielopozycyjny formularz i osobne udostępnianie w szczegółach. Zapis korzysta z czytelnego bloku w istniejącym polu notes, więc nie ma nowego pola odrzucanego przez starszy Windows. Zwykłe notatki są oddzielone w iOS; nierozpoznany ręcznie zmieniony blok pozostaje zwykłym tekstem i nie jest usuwany.

Dodano testy modelu Swift: dwa urządzenia, adresy IPv4/IPv6 i prefiksy zachowane jako tekst, zapis/odczyt, wykluczenie pozostałych notatek z udostępniania, usunięcie planu i kopia danych. Workflow uwzględnia nowy model w kompilacji testów. Testy te nie były uruchomione w tej sesji z powodu braku Swift/Xcode/SDK iOS. Nie potwierdzono natywnego formularza ani systemowego udostępniania. Nie wysłano wiadomości.

Lokalnie sprawdzono wersje, konfigurację YAML/plist, 6 testów metadanych wydania i ZIP. Nie są to testy aplikacji i nie zastępują nowego Actions. Osobny edytor adresacji Windows nie został dodany. Poprzednie nierozstrzygnięte ograniczenia widżetu i importu danych pozostają.
