# Finanse i Sejf — integracja źródeł, 26.11.2026

Baza: przesłany EV app iOS 1.22.1 - projekt.zip.
Zmiany lokalne w kodzie. Nie jest to IPA. Nie wysyłano na GitHub i nie uruchamiano Xcode.
Pozostawiono numer, identyfikator aplikacji, logo i stylistykę przesłanej bazy.

Dom: Pulpit, Finanse, Sejf, Kalendarz, Ustawienia.
Finanse: wypłaty, inne przychody, wydatki, edycja/usuwanie, podsumowanie miesiąca.
Kwoty zapisują się w całkowitych groszach w opcjonalnym polu ev rekordów.
Starsze rekordy bez ev pozostają odczytywalne. Zwykłe listy i zbiorczy PDF pomijają nowe moduły.

Sejf przeniesiono z wcześniejszego lokalnego projektu:
szyfrowane hasła, Face ID po skonfigurowaniu, PIN 4 cyfry, limit prób,
30 sekund bezczynności, blokada po opuszczeniu, pliki i poufne elementy,
aparat do sejfu, prywatna przeglądarka. Hasło główne i odzyskiwanie w podmenu.
Dołączono uprawnienia aparatu, mikrofonu, biblioteki i Face ID oraz obserwator okna.
Załączniki sejfu są objęte istniejącym mechanizmem kopii/synchronizacji.
iOS nie pozwala niezawodnie zablokować pierwszego pojedynczego zrzutu.
Nie wykonuje się automatycznego czyszczenia całej galerii ani systemowego kosza.
Przenoszenie wybranego oryginału wymaga możliwości i zgody udostępnianych przez iOS.

Weryfikacja tej integracji:
- 6 istniejących testów Python dotyczących walidacji paczek przechodzi;
  te testy NIE sprawdzają działania nowych ekranów.
- Windows odczytuje publiczny wektor szyfrowania iOS w teście zgodności.
- Brak kompilacji Swift/Xcode i testu na iPhonie w tym środowisku.
Przed instalacją konieczne są kompilacja i testy natywne; projekt nie jest oznaczony jako gotowe wydanie.
