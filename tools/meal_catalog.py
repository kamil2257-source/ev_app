# -*- coding: utf-8 -*-
"""Single source of the EV app meal catalog (Dom -> Jadłospis).

Generates:
  Windows: src/meal-catalog.js
  iPhone:  Shared/MealCatalog.swift
Ingredient amounts are per person; the app scales them by family size.
Dish ids are stable and stored in synced records - never rename them.
"""
import json, sys

B, L, D = 'breakfast', 'lunch', 'dinner'

# (id, type, name, minutes, [(ingredient, amount_per_person, unit, shop_category)], [tips])
DISHES = [
 # ---- Śniadania ----
 ('b-owsianka', B, 'Owsianka z jabłkiem i cynamonem', 10,
  [('Płatki owsiane', 50, 'g', 'Suche produkty'), ('Mleko', 200, 'ml', 'Nabiał'), ('Jabłko', 0.5, 'szt.', 'Warzywa i owoce'), ('Miód', 1, 'łyżeczka', 'Suche produkty')],
  ['Zagotuj mleko, wsyp płatki i gotuj 3–4 minuty, mieszając.', 'Jabłko zetrzyj lub pokrój w kostkę i dodaj pod koniec gotowania.', 'Dopraw cynamonem i miodem już na talerzu.']),
 ('b-jajecznica', B, 'Jajecznica ze szczypiorkiem i pieczywem', 10,
  [('Jajka', 2, 'szt.', 'Nabiał'), ('Masło', 10, 'g', 'Nabiał'), ('Szczypiorek', 0.25, 'pęczek', 'Warzywa i owoce'), ('Chleb', 2, 'kromki', 'Pieczywo'), ('Pomidor', 0.5, 'szt.', 'Warzywa i owoce')],
  ['Rozgrzej masło na małym ogniu – jajka nie mogą się przypalić.', 'Mieszaj powoli, zdejmij z ognia, gdy są jeszcze lekko wilgotne.', 'Posyp szczypiorkiem, podawaj z pieczywem i pomidorem.']),
 ('b-twarozek', B, 'Twarożek z rzodkiewką i szczypiorkiem', 10,
  [('Twaróg półtłusty', 80, 'g', 'Nabiał'), ('Jogurt naturalny', 50, 'g', 'Nabiał'), ('Rzodkiewka', 3, 'szt.', 'Warzywa i owoce'), ('Szczypiorek', 0.25, 'pęczek', 'Warzywa i owoce'), ('Chleb', 2, 'kromki', 'Pieczywo')],
  ['Rozgnieć twaróg widelcem z jogurtem do kremowej konsystencji.', 'Dodaj pokrojoną rzodkiewkę i szczypiorek, dopraw solą i pieprzem.']),
 ('b-nalesniki', B, 'Naleśniki z serem i owocami', 30,
  [('Mąka pszenna', 50, 'g', 'Suche produkty'), ('Mleko', 120, 'ml', 'Nabiał'), ('Jajka', 0.5, 'szt.', 'Nabiał'), ('Twaróg półtłusty', 60, 'g', 'Nabiał'), ('Owoce sezonowe', 80, 'g', 'Warzywa i owoce')],
  ['Ciasto zmiksuj i odstaw na 10 minut – naleśniki nie będą się rwać.', 'Smaż na dobrze rozgrzanej, lekko natłuszczonej patelni.', 'Twaróg wymieszaj z odrobiną cukru lub jogurtu.']),
 ('b-kanapki-szynka', B, 'Kanapki z szynką, serem i warzywami', 10,
  [('Chleb razowy', 2, 'kromki', 'Pieczywo'), ('Szynka', 40, 'g', 'Mięso i ryby'), ('Ser żółty', 30, 'g', 'Nabiał'), ('Sałata', 2, 'liście', 'Warzywa i owoce'), ('Ogórek', 0.5, 'szt.', 'Warzywa i owoce')],
  ['Najpierw sałata, potem wędlina – pieczywo nie nasiąknie.', 'Dzieciom pokrój kanapki na mniejsze kawałki.']),
 ('b-jogurt-granola', B, 'Jogurt z granolą i owocami', 5,
  [('Jogurt naturalny', 180, 'g', 'Nabiał'), ('Granola', 40, 'g', 'Suche produkty'), ('Banan', 0.5, 'szt.', 'Warzywa i owoce'), ('Owoce sezonowe', 60, 'g', 'Warzywa i owoce')],
  ['Granolę dodaj tuż przed jedzeniem, żeby pozostała chrupiąca.']),
 ('b-omlet', B, 'Omlet z warzywami', 15,
  [('Jajka', 2, 'szt.', 'Nabiał'), ('Papryka', 0.25, 'szt.', 'Warzywa i owoce'), ('Pomidor', 0.5, 'szt.', 'Warzywa i owoce'), ('Ser żółty', 20, 'g', 'Nabiał'), ('Masło', 5, 'g', 'Nabiał')],
  ['Warzywa podsmaż krótko, zalej roztrzepanymi jajkami.', 'Smaż pod przykryciem na małym ogniu, na koniec posyp serem.']),
 ('b-placuszki', B, 'Placuszki bananowe', 20,
  [('Banan', 1, 'szt.', 'Warzywa i owoce'), ('Jajka', 1, 'szt.', 'Nabiał'), ('Mąka pszenna', 30, 'g', 'Suche produkty'), ('Jogurt naturalny', 60, 'g', 'Nabiał')],
  ['Rozgnieć bardzo dojrzałe banany – placki będą słodkie bez cukru.', 'Smaż małe placuszki na średnim ogniu po 2 minuty z każdej strony.']),
 ('b-parowki', B, 'Parówki z pieczywem i warzywami', 10,
  [('Parówki', 2, 'szt.', 'Mięso i ryby'), ('Bułki', 1, 'szt.', 'Pieczywo'), ('Ketchup', 1, 'łyżka', 'Suche produkty'), ('Ogórek', 0.5, 'szt.', 'Warzywa i owoce')],
  ['Parówki wkładaj do gorącej, ale niewrzącej wody – nie popękają.']),
 ('b-pasta-jajeczna', B, 'Pasta jajeczna na pieczywie', 15,
  [('Jajka', 1.5, 'szt.', 'Nabiał'), ('Majonez', 1, 'łyżka', 'Suche produkty'), ('Szczypiorek', 0.25, 'pęczek', 'Warzywa i owoce'), ('Chleb', 2, 'kromki', 'Pieczywo')],
  ['Jajka gotuj 9 minut od zagotowania i od razu przelej zimną wodą.', 'Rozgnieć widelcem z majonezem i szczypiorkiem.']),
 ('b-kasza-manna', B, 'Kasza manna na mleku z musem owocowym', 10,
  [('Kasza manna', 40, 'g', 'Suche produkty'), ('Mleko', 250, 'ml', 'Nabiał'), ('Mus owocowy', 60, 'g', 'Suche produkty')],
  ['Kaszę wsypuj cienkim strumieniem do gorącego mleka, cały czas mieszając.']),
 ('b-tosty', B, 'Tosty z serem i pomidorem', 10,
  [('Chleb tostowy', 2, 'kromki', 'Pieczywo'), ('Ser żółty', 40, 'g', 'Nabiał'), ('Pomidor', 0.5, 'szt.', 'Warzywa i owoce'), ('Masło', 5, 'g', 'Nabiał')],
  ['Posmaruj chleb masłem od zewnątrz – tost będzie złocisty.']),
 ('b-awokado', B, 'Pieczywo z awokado i jajkiem', 15,
  [('Chleb razowy', 2, 'kromki', 'Pieczywo'), ('Awokado', 0.5, 'szt.', 'Warzywa i owoce'), ('Jajka', 1, 'szt.', 'Nabiał'), ('Cytryna', 0.25, 'szt.', 'Warzywa i owoce')],
  ['Awokado skrop cytryną – nie ściemnieje.', 'Jajko ugotuj na miękko (6 minut) lub usmaż sadzone.']),
 ('b-musli-mleko', B, 'Musli z mlekiem i owocami', 5,
  [('Musli', 50, 'g', 'Suche produkty'), ('Mleko', 200, 'ml', 'Nabiał'), ('Owoce sezonowe', 80, 'g', 'Warzywa i owoce')],
  ['Dla młodszych dzieci zalej musli wcześniej, aby zmiękło.']),

 # ---- Obiady ----
 ('l-schabowy', L, 'Kotlet schabowy z ziemniakami i mizerią', 50,
  [('Schab', 150, 'g', 'Mięso i ryby'), ('Jajka', 0.5, 'szt.', 'Nabiał'), ('Bułka tarta', 25, 'g', 'Suche produkty'), ('Ziemniaki', 250, 'g', 'Warzywa i owoce'), ('Ogórek', 1, 'szt.', 'Warzywa i owoce'), ('Śmietana 18%', 40, 'g', 'Nabiał')],
  ['Rozbij schab przez folię na grubość ok. 1 cm.', 'Panieruj w mące, jajku i bułce tartej; smaż na rozgrzanym tłuszczu po 3–4 minuty z każdej strony.', 'Mizerię przygotuj tuż przed podaniem, żeby ogórki nie puściły wody.']),
 ('l-pomidorowa', L, 'Zupa pomidorowa z makaronem', 60,
  [('Udka z kurczaka', 120, 'g', 'Mięso i ryby'), ('Włoszczyzna', 0.25, 'opak.', 'Warzywa i owoce'), ('Passata pomidorowa', 125, 'ml', 'Suche produkty'), ('Makaron', 40, 'g', 'Suche produkty'), ('Śmietana 18%', 30, 'g', 'Nabiał')],
  ['Ugotuj bulion na mięsie i włoszczyźnie (ok. 45 minut).', 'Dodaj passatę, zagotuj, zabiel śmietaną zahartowaną gorącą zupą.', 'Makaron gotuj osobno – zupa nie zgęstnieje następnego dnia.']),
 ('l-spaghetti', L, 'Spaghetti bolognese', 40,
  [('Makaron spaghetti', 100, 'g', 'Suche produkty'), ('Mięso mielone', 120, 'g', 'Mięso i ryby'), ('Passata pomidorowa', 150, 'ml', 'Suche produkty'), ('Cebula', 0.25, 'szt.', 'Warzywa i owoce'), ('Marchew', 0.25, 'szt.', 'Warzywa i owoce'), ('Ser parmezan', 10, 'g', 'Nabiał')],
  ['Podsmaż cebulę i startą marchew, dodaj mięso i smaż, aż straci różowy kolor.', 'Wlej passatę i duś 20 minut pod przykryciem.', 'Makaron gotuj al dente w osolonej wodzie.']),
 ('l-pierogi', L, 'Pierogi ruskie z cebulką', 20,
  [('Pierogi ruskie', 250, 'g', 'Mrożonki i gotowe'), ('Cebula', 0.5, 'szt.', 'Warzywa i owoce'), ('Masło', 10, 'g', 'Nabiał'), ('Śmietana 18%', 40, 'g', 'Nabiał')],
  ['Gotuj partiami w dużym garnku, 2–3 minuty od wypłynięcia.', 'Cebulę zeszklij na maśle i polej nią pierogi.']),
 ('l-kurczak-ryz', L, 'Kurczak w sosie śmietanowym z ryżem', 35,
  [('Filet z kurczaka', 150, 'g', 'Mięso i ryby'), ('Ryż', 70, 'g', 'Suche produkty'), ('Śmietana 18%', 50, 'g', 'Nabiał'), ('Pieczarki', 60, 'g', 'Warzywa i owoce'), ('Brokuł', 0.25, 'szt.', 'Warzywa i owoce')],
  ['Kurczaka pokrój w kostkę, obsmaż, dodaj pieczarki.', 'Zalej śmietaną z odrobiną wody, duś 10 minut.', 'Brokuł gotuj na parze 5 minut – zostanie zielony.']),
 ('l-gulasz', L, 'Gulasz wieprzowy z kaszą', 90,
  [('Łopatka wieprzowa', 150, 'g', 'Mięso i ryby'), ('Kasza jęczmienna', 70, 'g', 'Suche produkty'), ('Cebula', 0.5, 'szt.', 'Warzywa i owoce'), ('Papryka', 0.5, 'szt.', 'Warzywa i owoce'), ('Ogórek kiszony', 1, 'szt.', 'Warzywa i owoce')],
  ['Obsmaż mięso partiami – lepiej się zrumieni.', 'Duś z cebulą i papryką ok. 1 godziny, podlewając wodą.', 'Podawaj z kaszą i ogórkiem kiszonym.']),
 ('l-ryba', L, 'Pieczona ryba z ziemniakami i surówką', 40,
  [('Filet z dorsza', 150, 'g', 'Mięso i ryby'), ('Ziemniaki', 250, 'g', 'Warzywa i owoce'), ('Marchew', 1, 'szt.', 'Warzywa i owoce'), ('Jabłko', 0.5, 'szt.', 'Warzywa i owoce'), ('Cytryna', 0.25, 'szt.', 'Warzywa i owoce')],
  ['Rybę skrop cytryną, dopraw i piecz 15–18 minut w 200°C.', 'Surówka: starta marchew z jabłkiem i odrobiną soku z cytryny.']),
 ('l-rosol', L, 'Rosół z makaronem', 150,
  [('Porcja rosołowa', 200, 'g', 'Mięso i ryby'), ('Włoszczyzna', 0.25, 'opak.', 'Warzywa i owoce'), ('Makaron nitki', 40, 'g', 'Suche produkty'), ('Natka pietruszki', 0.25, 'pęczek', 'Warzywa i owoce')],
  ['Gotuj na bardzo małym ogniu, zbierając szumowiny – rosół będzie klarowny.', 'Opaloną cebulę dodaj dla koloru i smaku.']),
 ('l-pulpety', L, 'Pulpety w sosie pomidorowym z ziemniakami', 50,
  [('Mięso mielone', 130, 'g', 'Mięso i ryby'), ('Jajka', 0.25, 'szt.', 'Nabiał'), ('Bułka tarta', 10, 'g', 'Suche produkty'), ('Passata pomidorowa', 120, 'ml', 'Suche produkty'), ('Ziemniaki', 250, 'g', 'Warzywa i owoce')],
  ['Formuj pulpety mokrymi dłońmi.', 'Gotuj je 15 minut w sosie pomidorowym na małym ogniu.']),
 ('l-leczo', L, 'Leczo z kiełbasą i pieczywem', 35,
  [('Kiełbasa', 80, 'g', 'Mięso i ryby'), ('Papryka', 1, 'szt.', 'Warzywa i owoce'), ('Cukinia', 0.5, 'szt.', 'Warzywa i owoce'), ('Cebula', 0.5, 'szt.', 'Warzywa i owoce'), ('Passata pomidorowa', 100, 'ml', 'Suche produkty'), ('Chleb', 1, 'kromka', 'Pieczywo')],
  ['Najpierw kiełbasa i cebula, potem papryka, na końcu cukinia.', 'Duś 15–20 minut, dopraw papryką słodką.']),
 ('l-placki', L, 'Placki ziemniaczane ze śmietaną', 40,
  [('Ziemniaki', 300, 'g', 'Warzywa i owoce'), ('Cebula', 0.25, 'szt.', 'Warzywa i owoce'), ('Jajka', 0.5, 'szt.', 'Nabiał'), ('Mąka pszenna', 15, 'g', 'Suche produkty'), ('Śmietana 18%', 40, 'g', 'Nabiał')],
  ['Odciśnij nadmiar soku z tartych ziemniaków.', 'Smaż cienkie placki na dobrze rozgrzanym oleju.']),
 ('l-krupnik', L, 'Krupnik z kaszą jęczmienną', 60,
  [('Udka z kurczaka', 100, 'g', 'Mięso i ryby'), ('Kasza jęczmienna', 30, 'g', 'Suche produkty'), ('Ziemniaki', 100, 'g', 'Warzywa i owoce'), ('Włoszczyzna', 0.25, 'opak.', 'Warzywa i owoce')],
  ['Kaszę wsyp, gdy mięso jest prawie miękkie.', 'Na koniec dodaj natkę pietruszki.']),
 ('l-makaron-szpinak', L, 'Makaron z kurczakiem i szpinakiem', 25,
  [('Makaron penne', 100, 'g', 'Suche produkty'), ('Filet z kurczaka', 120, 'g', 'Mięso i ryby'), ('Szpinak', 50, 'g', 'Warzywa i owoce'), ('Śmietana 18%', 50, 'g', 'Nabiał'), ('Czosnek', 1, 'ząbek', 'Warzywa i owoce')],
  ['Szpinak dodaj na samym końcu – zwiędnie w minutę.', 'Wymieszaj sos z makaronem i odrobiną wody z gotowania.']),
 ('l-golabki', L, 'Gołąbki w sosie pomidorowym', 120,
  [('Kapusta biała', 0.15, 'główki', 'Warzywa i owoce'), ('Mięso mielone', 120, 'g', 'Mięso i ryby'), ('Ryż', 30, 'g', 'Suche produkty'), ('Passata pomidorowa', 120, 'ml', 'Suche produkty')],
  ['Sparz liście kapusty i zetnij grube nerwy.', 'Duś gołąbki ok. 60 minut lub piecz pod przykryciem.']),
 ('l-zurek', L, 'Żurek z jajkiem i kiełbasą', 45,
  [('Zakwas na żurek', 125, 'ml', 'Suche produkty'), ('Kiełbasa biała', 80, 'g', 'Mięso i ryby'), ('Ziemniaki', 150, 'g', 'Warzywa i owoce'), ('Jajka', 1, 'szt.', 'Nabiał'), ('Czosnek', 1, 'ząbek', 'Warzywa i owoce')],
  ['Kiełbasę gotuj w wywarze 20 minut, potem wlej zakwas.', 'Dopraw majerankiem i czosnkiem.']),
 ('l-udka', L, 'Pieczone udka z warzywami', 60,
  [('Udka z kurczaka', 250, 'g', 'Mięso i ryby'), ('Ziemniaki', 200, 'g', 'Warzywa i owoce'), ('Marchew', 1, 'szt.', 'Warzywa i owoce'), ('Cebula', 0.5, 'szt.', 'Warzywa i owoce')],
  ['Natrzyj udka przyprawami i olejem, piecz 50 minut w 200°C.', 'Warzywa ułóż pod mięsem – nasiąkną sokiem.']),
 ('l-kopytka', L, 'Kopytka z sosem pieczarkowym', 40,
  [('Kopytka', 250, 'g', 'Mrożonki i gotowe'), ('Pieczarki', 100, 'g', 'Warzywa i owoce'), ('Śmietana 18%', 50, 'g', 'Nabiał'), ('Cebula', 0.25, 'szt.', 'Warzywa i owoce')],
  ['Pieczarki smaż na mocnym ogniu, aż odparuje woda.', 'Dodaj śmietanę i zagotuj, dopraw pieprzem.']),
 ('l-ogorkowa', L, 'Zupa ogórkowa', 50,
  [('Ogórek kiszony', 2, 'szt.', 'Warzywa i owoce'), ('Ziemniaki', 150, 'g', 'Warzywa i owoce'), ('Włoszczyzna', 0.25, 'opak.', 'Warzywa i owoce'), ('Śmietana 18%', 30, 'g', 'Nabiał')],
  ['Ogórki dodaj, gdy ziemniaki są miękkie – nie stwardnieją.', 'Wlej trochę zalewy z ogórków dla smaku.']),
 ('l-risotto', L, 'Kasza bulgur z warzywami i indykiem', 30,
  [('Kasza bulgur', 70, 'g', 'Suche produkty'), ('Filet z indyka', 120, 'g', 'Mięso i ryby'), ('Cukinia', 0.5, 'szt.', 'Warzywa i owoce'), ('Papryka', 0.5, 'szt.', 'Warzywa i owoce')],
  ['Bulgur zalej wrzącą wodą 2:1 i odstaw pod przykryciem na 15 minut.', 'Indyka i warzywa podsmaż na patelni, wymieszaj z kaszą.']),

 # ---- Kolacje ----
 ('d-salatka-grecka', D, 'Sałatka grecka z pieczywem', 15,
  [('Sałata', 3, 'liście', 'Warzywa i owoce'), ('Pomidor', 1, 'szt.', 'Warzywa i owoce'), ('Ogórek', 0.5, 'szt.', 'Warzywa i owoce'), ('Ser feta', 40, 'g', 'Nabiał'), ('Oliwki', 20, 'g', 'Suche produkty'), ('Chleb', 1, 'kromka', 'Pieczywo')],
  ['Polej oliwą i dopraw oregano tuż przed podaniem.']),
 ('d-zapiekanki', D, 'Zapiekanki z pieczarkami i serem', 20,
  [('Bagietka', 0.5, 'szt.', 'Pieczywo'), ('Pieczarki', 60, 'g', 'Warzywa i owoce'), ('Ser żółty', 40, 'g', 'Nabiał'), ('Ketchup', 1, 'łyżka', 'Suche produkty')],
  ['Podsmaż pieczarki, aż odparują.', 'Zapiekaj 8–10 minut w 200°C, aż ser się rozpuści.']),
 ('d-kanapki-twarog', D, 'Kanapki z pastą z twarogu i pomidorem', 10,
  [('Chleb', 2, 'kromki', 'Pieczywo'), ('Twaróg półtłusty', 60, 'g', 'Nabiał'), ('Pomidor', 0.5, 'szt.', 'Warzywa i owoce'), ('Szczypiorek', 0.25, 'pęczek', 'Warzywa i owoce')],
  ['Pastę możesz przygotować rano i trzymać w lodówce.']),
 ('d-wrap', D, 'Tortille z kurczakiem i warzywami', 20,
  [('Tortille', 1, 'szt.', 'Pieczywo'), ('Filet z kurczaka', 80, 'g', 'Mięso i ryby'), ('Sałata', 2, 'liście', 'Warzywa i owoce'), ('Pomidor', 0.5, 'szt.', 'Warzywa i owoce'), ('Jogurt naturalny', 40, 'g', 'Nabiał')],
  ['Kurczaka pokrój w paski i usmaż z przyprawą do gyrosa.', 'Sos: jogurt z czosnkiem i ziołami.']),
 ('d-zupa-krem', D, 'Krem z dyni lub marchwi z grzankami', 35,
  [('Dynia lub marchew', 200, 'g', 'Warzywa i owoce'), ('Ziemniaki', 80, 'g', 'Warzywa i owoce'), ('Cebula', 0.25, 'szt.', 'Warzywa i owoce'), ('Śmietana 18%', 30, 'g', 'Nabiał'), ('Chleb', 1, 'kromka', 'Pieczywo')],
  ['Gotuj warzywa do miękkości i zmiksuj na gładko.', 'Grzanki podpiecz na suchej patelni.']),
 ('d-jajka-faszerowane', D, 'Jajka na twardo z warzywami i pieczywem', 15,
  [('Jajka', 2, 'szt.', 'Nabiał'), ('Majonez', 1, 'łyżka', 'Suche produkty'), ('Ogórek', 0.5, 'szt.', 'Warzywa i owoce'), ('Chleb', 2, 'kromki', 'Pieczywo')],
  ['Gotuj 9 minut od zagotowania i od razu schłodź.']),
 ('d-parowki-fasolka', D, 'Fasolka po bretońsku z pieczywem', 20,
  [('Fasolka po bretońsku', 200, 'g', 'Mrożonki i gotowe'), ('Chleb', 1, 'kromka', 'Pieczywo')],
  ['Podgrzewaj na małym ogniu, często mieszając.']),
 ('d-ryz-mleczny', D, 'Ryż na mleku z jabłkiem', 30,
  [('Ryż', 40, 'g', 'Suche produkty'), ('Mleko', 250, 'ml', 'Nabiał'), ('Jabłko', 0.5, 'szt.', 'Warzywa i owoce')],
  ['Gotuj na małym ogniu pod przykryciem, mieszając co kilka minut.', 'Jabłko podduś z cynamonem.']),
 ('d-salatka-makaron', D, 'Sałatka makaronowa z tuńczykiem', 20,
  [('Makaron świderki', 60, 'g', 'Suche produkty'), ('Tuńczyk w puszce', 0.5, 'puszki', 'Suche produkty'), ('Kukurydza', 40, 'g', 'Suche produkty'), ('Ogórek kiszony', 1, 'szt.', 'Warzywa i owoce'), ('Majonez', 1, 'łyżka', 'Suche produkty')],
  ['Ostudź makaron przed wymieszaniem – sałatka nie będzie klejąca.']),
 ('d-pizza', D, 'Domowa pizza na cienkim cieście', 45,
  [('Mąka pszenna', 80, 'g', 'Suche produkty'), ('Drożdże', 3, 'g', 'Suche produkty'), ('Passata pomidorowa', 40, 'ml', 'Suche produkty'), ('Ser mozzarella', 50, 'g', 'Nabiał'), ('Szynka', 30, 'g', 'Mięso i ryby')],
  ['Ciasto wyrabiaj 5 minut i odstaw na 30 minut w ciepłe miejsce.', 'Piecz w najwyższej temperaturze piekarnika 10–12 minut.']),
 ('d-twarozek-ziemniaki', D, 'Gzik z ziemniakami w mundurkach', 30,
  [('Ziemniaki', 250, 'g', 'Warzywa i owoce'), ('Twaróg półtłusty', 80, 'g', 'Nabiał'), ('Śmietana 18%', 30, 'g', 'Nabiał'), ('Cebula', 0.25, 'szt.', 'Warzywa i owoce')],
  ['Ziemniaki dokładnie umyj i gotuj w skórce 20–25 minut.', 'Gzik: twaróg ze śmietaną, drobno posiekaną cebulą i szczypiorkiem.']),
 ('d-kasza-warzywa', D, 'Kuskus z warzywami i fetą', 15,
  [('Kuskus', 60, 'g', 'Suche produkty'), ('Papryka', 0.5, 'szt.', 'Warzywa i owoce'), ('Ogórek', 0.5, 'szt.', 'Warzywa i owoce'), ('Ser feta', 30, 'g', 'Nabiał')],
  ['Kuskus zalej wrzątkiem 1:1 i przykryj na 5 minut.']),
 ('d-grzanki-jajko', D, 'Francuskie tosty z jajkiem', 15,
  [('Chleb tostowy', 2, 'kromki', 'Pieczywo'), ('Jajka', 1, 'szt.', 'Nabiał'), ('Mleko', 50, 'ml', 'Nabiał')],
  ['Namocz pieczywo krótko w jajku z mlekiem i smaż na maśle.']),
 ('d-zupa-jarzynowa', D, 'Zupa jarzynowa', 40,
  [('Mrożone warzywa', 150, 'g', 'Mrożonki i gotowe'), ('Ziemniaki', 100, 'g', 'Warzywa i owoce'), ('Natka pietruszki', 0.25, 'pęczek', 'Warzywa i owoce')],
  ['Mrożonych warzyw nie rozmrażaj – wrzuć wprost do wrzątku.']),
]

UNIT_PLURAL_SAFE = True

def validate():
    ids = set()
    for d in DISHES:
        assert d[0] not in ids, d[0]; ids.add(d[0])
        assert d[1] in (B, L, D)
        assert d[4] and d[5]
    counts = {t: sum(1 for d in DISHES if d[1] == t) for t in (B, L, D)}
    assert all(c >= 8 for c in counts.values()), counts
    return counts

def as_dicts():
    return [{'id': i, 'meal': t, 'name': n, 'minutes': m,
             'ingredients': [{'name': a, 'amount': q, 'unit': u, 'category': c} for a, q, u, c in ing],
             'tips': tips} for i, t, n, m, ing, tips in DISHES]

def js():
    data = json.dumps(as_dicts(), ensure_ascii=False, separators=(',', ':'))
    return ("'use strict';\n// Wygenerowano z tools/meal_catalog.py. Identyfikatory dań są zapisywane w danych — nie zmieniaj ich.\n"
            "(function(root,factory){if(typeof module==='object'&&module.exports)module.exports=factory();else root.MealCatalog=factory();})(typeof globalThis!=='undefined'?globalThis:this,function(){\n"
            "const dishes=" + data + ";\nreturn {dishes};\n});\n")

def swift_str(s):
    return '"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'

def swift():
    out = ["import Foundation", "", "// Wygenerowano z tools/meal_catalog.py. Identyfikatory dań są zapisywane w danych — nie zmieniaj ich.",
           "struct MealIngredient: Hashable { let name: String; let amount: Double; let unit: String; let category: String }",
           "struct MealDish: Identifiable, Hashable { let id: String; let meal: String; let name: String; let minutes: Int; let ingredients: [MealIngredient]; let tips: [String] }",
           "enum MealCatalog {", "    static let dishes: [MealDish] = ["]
    for d in as_dicts():
        ing = ', '.join('.init(name: %s, amount: %r, unit: %s, category: %s)' % (swift_str(i['name']), float(i['amount']), swift_str(i['unit']), swift_str(i['category'])) for i in d['ingredients'])
        tips = ', '.join(swift_str(t) for t in d['tips'])
        out.append('        .init(id: %s, meal: %s, name: %s, minutes: %d, ingredients: [%s], tips: [%s]),' % (swift_str(d['id']), swift_str(d['meal']), swift_str(d['name']), d['minutes'], ing, tips))
    out += ["    ]", "}", ""]
    return '\n'.join(out)

if __name__ == '__main__':
    print(validate(), file=sys.stderr)
    win, ios = sys.argv[1], sys.argv[2]
    open(win, 'w', encoding='utf8').write(js())
    open(ios, 'w', encoding='utf8').write(swift())
