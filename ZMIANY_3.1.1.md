# EV app iOS 3.1.1

## Poprawki
- **Usuwanie notatek** — usunięta notatka nie wraca już po zamknięciu ekranu (zapis przy wyjściu odtwarzał ją).
- **„Zapłacone” bez duplikatów** — wydatek trafia do miesiąca terminu, a w jednym miesiącu powstaje najwyżej jeden wpis z danej płatności. Wcześniej zaległa płatność dodawała kolejne kopie z dzisiejszą datą.
- **Przywracanie wykonanych zadań i usterek** — status „Do zrobienia”, „W toku” lub „Zablokowane” w edycji otwiera wpis ponownie; w szczegółach są przyciski „Przywróć: Do zrobienia” i „Przywróć: W toku” (także z historii prac). Cofnięty wpis znika z historii.

## Nowe: stałe wydatki
- Sekcja **„Stałe wydatki · miesiąc”** w Finansach: abonamenty, raty i rachunki do zaznaczenia i dodania jednym dotknięciem („Dodaj zaznaczone”).
- **Pomiń w tym miesiącu / Usuń z miesiąca** — wydatek znika tylko z wybranego miesiąca i wraca w kolejnych; „Przywróć” cofa pominięcie.
- Przełącznik **„Stały wydatek”** w formularzu wydatku, **„Z poprzedniego miesiąca”** — kopiowanie wydatków z poprzedniego miesiąca (opcjonalnie jako stałe).
- **Powtórzone wydatki** — wykrywanie kopii tego samego wydatku w jednym miesiącu i przycisk „Zostaw jeden”.
- Płatność może być bez przypomnienia (stały wydatek); „Płatności z przypomnieniem” pokazują tylko te z przypomnieniem.
- Zapis zgodny z Windows 3.1.1 (paymentPeriod, startMonth, skipMonths).
