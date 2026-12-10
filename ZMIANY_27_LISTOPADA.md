# Zmiany do paczki iPhone
- Dom: łagodny niebieski #78B5E8. Praca: łagodny zielony #63C77A.
- Dom bez sekcji dokumentacji zawodowej, folderów robót i licznika usterek. Pulpit prezentuje domowe zadania.
- Sekcja Urządzenia i wybór urządzenia usunięte z interfejsu obu modułów; dane nie są kasowane.
- Face ID i PIN czterocyfrowy: istniejąca obsługa sejfu zachowana.
- Skopiowany login lub hasło można wkleić do innej aplikacji przez 30 sekund. Przełączenie aplikacji blokuje sejf, ale nie kasuje od razu schowka.
- W szczegółach hasła dodano otwieranie witryny w domyślnej przeglądarce.

Nie dodano systemowego rozszerzenia AutoFill: Chrome/Safari i inne aplikacje nie proponują automatycznie haseł z tego sejfu. Dostępne jest ręczne kopiowanie i wklejanie.
Projekt wymaga budowy IPA w GitHub Actions. Lokalnie sprawdzono składnię zmienionych plików Swift i 6 testów walidacji; nie wykonano kompilacji Xcode ani testu na telefonie.
