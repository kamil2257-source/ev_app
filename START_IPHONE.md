# iPhone — zbudowanie IPA na GitHubie

To jest projekt źródłowy EV app iOS 2.6.0 z modułami Finanse i Sejf w sekcji Dom, a nie gotowy plik IPA.

1. Rozpakuj ZIP na komputerze.
2. Otwórz swoje prywatne repozytorium GitHub. Wgraj zawartość rozpakowanego folderu do głównego katalogu repozytorium (nie sam ZIP). Uwzględnij folder `.github` z plikiem `workflows/build-ipa.yml`.
3. Otwórz Actions → EV app iOS — zbuduj IPA → Run workflow. Pozostaw widget_data wyłączone, chyba że masz odpowiednie uprawnienia Apple App Groups.
4. Zaczekaj na zielony wynik. Na dole zakończonego uruchomienia pobierz artefakt „EV app iOS 2.6.0” (nie artefakt „testy”).
5. Rozpakuj pobrany artefakt. Znajdziesz w nim plik `.ipa`.
6. Przeciągnij IPA do Sideloadly, podłącz i odblokuj iPhone, zaakceptuj „Zaufaj”, wybierz urządzenie i swój Apple ID, następnie Start. Sideloadly podpisze aplikację Twoim kontem.

Nie potrzebujesz instalować Fluttera ani Xcode na Windows. Kompilacja odbywa się na runnerze macOS GitHub Actions. Konto GitHub musi mieć dostęp do Actions i dostępny limit czasu wykonywania.

Jeśli wynik będzie czerwony, nie uruchamiaj budowania wielokrotnie. Prześlij log nieudanego kroku.

Sprawdzono lokalnie 6 testów walidacji paczek oraz zgodność numerów wydania. Kompilacja i testy Xcode nie zostały jeszcze wykonane; brak potwierdzenia działania na fizycznym iPhonie. Opis zakresu i ograniczeń znajduje się w MODULY_DOM.md.

Alternatywa: uruchom AKTUALIZUJ_I_ZBUDUJ_iOS.cmd w rozpakowanym projekcie na Windows. Wymagane Git i GitHub CLI, dostęp do prywatnego repozytorium i uprawnienie do aktualizacji workflow. Skrypt prosi o potwierdzenie podmiany źródeł, uruchamia kompilację i weryfikuje sumę IPA. IPA z workflow jest niepodpisane; podpisz podczas instalacji.
