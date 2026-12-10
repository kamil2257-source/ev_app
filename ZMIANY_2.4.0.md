# EV app 2.4.0 — 30.11.2026

- Przywrócono rejestr urządzeń w module Praca i powiązania z obiektami, zadaniami, usterkami oraz przeglądami.
- Dom: Historia zadań pokazuje ukończone zadania, bez duplikatów zapisu Wykonana praca; ponowne otwarcie usuwa zadanie z tej listy. Data zakończenia pochodzi z istniejącego zapisu historii, jeśli jest dostępny.
- 50 opcji ikon technicznych i domowych, plus automatyczny dobór wg branży. Pole `iconID` jest opcjonalne, identyczne na obu platformach i zapisywane w obecnym JSON synchronizacji. Starsze rekordy bez tego pola działają bez migracji. Zalecana aktualizacja obu urządzeń przed edycją nowych ikon.
- Windows: Segoe UI Variable / Segoe UI; iOS: natywny San Francisco (Dynamic Type). Zmieniono też typografię widżetów i eksportów PDF; nie są wymagane dodatkowe pliki czcionek.
- Wykonane wpisy: kolor zielony o podwyższonym kontraście, znacznik Wykonane, w Windows dodatkowo tło i pasek.
- iOS: zakładka Historia zastępuje Ustawienia na dolnym pasku w Dom; Ustawienia są dostępne z Pulpitu. W Praca Urządzenia są dostępne w Instalacjach i z Pulpitu.
- Zaktualizowano lokalne widżety oraz plik `backend/widget.sql` dla widżetu chmurowego. Jeżeli używasz widżetu pobierającego dane przez RPC, nowa wersja funkcji SQL musi zostać wdrożona na własnym Supabase; nie wykonano wdrożenia na produkcji. Nie jest to konieczne do synchronizacji ikon między głównymi aplikacjami.
- Zachowano identyfikatory aplikacji, istniejące logo, dane i konfigurację synchronizacji. Zaleca się kopię danych przed aktualizacją.

## Weryfikacja
- Windows: 14/14 testów Node, kontrola składni JS/CJS.
- iOS: 6/6 testów walidacji wydania, kompilacja i wykonanie testów modelu Swift na Linux, kontrola składni plików Swift. Testy App Groups na Linux nie weryfikują dostępu do kontenera Apple.
- Nie zbudowano natywnych instalatorów EXE/IPA. Test interfejsu Chromium został zablokowany przez politykę środowiska; nie potwierdzono wyglądu i działania na Windows 11 ani iPhone. Wymagana kompilacja na docelowych platformach oraz test synchronizacji na żywo.
