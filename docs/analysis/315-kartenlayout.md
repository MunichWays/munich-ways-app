# #315 – Kartenlayout MunichWays: Radkarte nach Universalformel

Stand: 04.12.2026. Analyse auf App-Commit `443140e` (`master`, Version
`3.2.4+102`) und RadlNavi-Commit `c5d66c6` (nur gelesen). Mit KI anhand des
Codes, des [Sheets zur Universalformel](https://docs.google.com/spreadsheets/d/11exHG2LjnCirNlB3loxl1ayQnLALrXxG6uVRBk8ZEbo/edit?usp=sharing)
und des [OpenMapTiles-Schemas](https://openmaptiles.org/schema/#transportation)
erarbeitet. Stufe 1 ist inzwischen im Branch `feature/315-kartenlayout`
umgesetzt und im Handytest bestätigt (siehe unten).

Aktualisiert am 05.12.2026: Die gemeinsame Strategie für App und RadlNavi steht
im Doc [Fahrrad-Kartenlayer MunichWays – gemeinsame Analyse App #315 / RadlNavi #57](https://claude.ai/artifact/UZuvRFPWkg5NvBfHU4XzDF).
Alle Strategiefragen sind entschieden; die Zusammenfassung steht im Abschnitt
„Stufe 2“. Themen der Masterliste sind ein eigenes Projekt und nicht Teil
dieser Analyse.

User Stories:

- App, Stufe 1: [#315](https://github.com/MunichWays/munich-ways-app/issues/315)
- RadlNavi, Stufe 2: [munichways-radlnavi#57](https://github.com/MunichWays/munichways-radlnavi/issues/57)

Die Umsetzung von Stufe 1 beginnt erst, wenn der offene Stand von #316
(`bugfix/316-gps-warning-signal-only`, Build `+103`) in `master` gemergt ist,
und baut darauf auf. Beide berühren `map_screen.dart` und
`map_screen_model.dart`.

## Vorab im Branch: Vorbereitung auf RadlNavi für ganz Bayern

Auftrag vom 04.12.2026 nach einer Anweisung aus RadlNavi
([munichways-radlnavi#55](https://github.com/MunichWays/munichways-radlnavi/issues/55)).
Die Produktions-API routet nach der Umstellung ohne neues App-Release in ganz
Bayern. Die App darf deshalb keine eigene Oberbayern-Grenze mehr erzwingen.

| Stelle | Vorher | Jetzt |
| --- | --- | --- |
| Wahl RadlNavi oder BRouter | feste Grenze `assets/routing/oberbayern.json` | `RadlNaviRegion` lädt `https://radlnavi.munichways.de/region.json` einmal pro Start im Hintergrund und speichert sie. Gilt: gespeicherte Fassung, sonst die mitgelieferte Kopie `assets/routing/radlnavi_region.json` (Bayern, Stand 04.12.2026). Ungültige Dateien oder Dateien ohne München werden ignoriert. Routing wartet nie auf den Download. |
| Grenzlinie auf der Karte (bis Zoom 10) | Oberbayern | dieselbe Region, wird nach einem Download ersetzt |
| „POIs in der Nähe“ | Oberbayern | unverändert Oberbayern: die POI-Daten reichen nur so weit |
| RadlNavi-Zeitlimit beim ersten Routen | 20 s (Direkt/Entdecker 45 s) | ab 100 km Luftlinie 60 s; kürzere Routen und Neuberechnungen unverändert |
| Kartengrenzen | keine | unverändert |
| Adresssuche | weltweit plus Umgebung bevorzugt | unverändert; Treffer außerhalb der Region werden nicht verworfen, weil BRouter weltweit routet |
| Texte mit „Oberbayern“ | – | auf Bayern geändert (Commit `21c1aa7`) |
| Testbuilds | – | `RADLNAVI_API_URL` und `RADLNAVI_REGION_URL` per `--dart-define`; Release-Builds setzen sie nie |

Abweichung von der Anweisung: Ohne gespeicherte `region.json` gilt die
mitgelieferte Kopie der Bayern-Region statt „nicht prüfen“. Ändert RadlNavi
seine Region, muss diese Kopie aktualisiert werden. `oberbayern.json` bleibt
nur für „POIs in der Nähe“.

Messung der Bayern-Test-API am 04.12.2026 mit den Parametern der App: warm
0,5 s (Würzburg → Bamberg, 78 km) bis 2,6 s (Aschaffenburg → Passau, 400 km),
kalt 10–18 s.

## Bestätigter Umfang vom 04.12.2026

- Die Formel gilt nur für Wege ohne `class:bicycle`. Ist `class:bicycle`
  gesetzt, ist dieser Wert maßgeblich und reicht aus.
- Stufe 1 kommt zuerst: nur die App, nur der Kartenstil auf den vorhandenen
  OpenFreeMap-Daten.
- Darstellung: eigene, umschaltbare Kartenansicht neben „Standard“ und
  „Luftbild Bayern“, dezent, Vorbild OpenCycleMap.
- Stufe 2: Bewertungskacheln für ganz Bayern aus der RadlNavi-Pipeline, als
  eigene RadlNavi-Story.
- Regeln für die volle Formel (Stufe 2):
  - Hauptstraße ohne Rad-Angaben: schwarz.
  - Radwege neben Hauptstraßen werden wie die Hauptstraße bewertet; die
    Fahrbahn daneben bleibt neutral.
  - Betonpflaster (`paving_stones`) und Betonplatten (`concrete:plates`) sind
    neutral, nur Kopfsteinpflaster wird abgewertet. `compacted` wird nicht
    abgewertet.
  - Fahrradstraßen werden wie ihre Straßenart bewertet (meist residential,
    also gelb). Grün nur, wenn Kfz-Sperren erkennbar sind: modale Filter oder
    für Kfz gesperrte Abschnitte.
  - Unterschiedliche Straßenseiten: Es zählt die schlechtere Seite.
- Stufe 1:
  - Hauptstraßen rot. Ob es einen Radweg gibt, ist in den Daten nicht
    erkennbar, deshalb nicht schwarz.
  - Unbefestigte Wege und Straßen werden eine Stufe abgewertet. `compacted`
    lässt sich dort nicht von Erde und Gras trennen.
- Die Farben im Detail werden später festgelegt, auf Grundlage von Vergleichen
  zwischen OSM und den MunichWays-Bewertungen.

## Ausgangslage

### App

- Die Karte ist MapLibre mit OpenFreeMap im OpenMapTiles-Schema
  ([osm_openmaptiles_style.json](../../assets/map/osm_openmaptiles_style.json)).
- Das Radlayout entsteht beim Laden in `createCyclingMapStyle`
  ([dark_map_style.dart](../../lib/ui/map/dark_map_style.dart)):
  - Nebenstraßen bekommen einen gelblichen Ton (`#e2d39a`).
  - Befestigte Wege mit `bicycle=yes/designated` und asphaltierte Feldwege
    erscheinen petrol gestrichelt.
  - Die Shields der Straßennummern sind ausgeblendet.
- Kartenansichten: `MapBackground { standard, aerial }`
  ([map_background.dart](../../lib/model/map_background.dart)), Auswahl als
  Kacheln im Fenster „Karten“
  ([bikenet_selection_sheet.dart](../../lib/ui/map/map_overlay/bikenet_selection_sheet.dart)).
  Gespeichert wird die Wahl in `settings_store.dart`. Während der Navigation
  ist der Wechsel gesperrt (`canChangeMapBackground`). Das Luftbild ist eine
  Stilvariante (`createAerialMapStyle`), die über dem Anker `housenumber`
  ansetzt.
- Netze darüber:
  - Das RadlVorrangNetz liegt der App bei.
  - „Weitere Strecken“ ist `happy_bike_level_oberbayern.geojson`: 9,7 MB, nur
    Wege mit `class:bicycle`, standardmäßig sichtbar. Die Datei wird wegen
    Android-Hängern im UI-Isolate geparst
    ([munichways_api.dart](../../lib/api/munichways/munichways_api.dart)).
  - Linienbreite: 1,2 / 2,5 / 3,5 px bei Zoom 11 / 14 / 17, Randlinie
    3,2 / 4,5 / 5,5 px. Rot und Schwarz sind gestrichelt.
- Diese Angaben enthält die OpenMapTiles-Ebene `transportation` überhaupt:
  - `class`:
    - `minor` umfasst residential, unclassified, living_street und road.
    - Außerdem `service`, `track`, `path`, primary bis tertiary, motorway und
      trunk.
  - `subclass`: bei `path` die Werte cycleway, footway, path, pedestrian,
    steps und weitere.
  - `service`, `access`: nur `no`, `private` wird zu `no`.
  - `bicycle`: der Wert aus OSM.
  - `surface`: nur `paved` oder `unpaved`. Kopfsteinpflaster und `sett`
    zählen als `paved`, `compacted` als `unpaved`.
  - Es fehlen `smoothness`, die Breite, `cycleway:*`, `class:bicycle`,
    `bicycle_road` und eine OSM-ID je Weg.

### RadlNavi

- Der Hintergrund ist ein OSM-Rasterbild (Leaflet). Die Bewertungsfarben
  kommen aus dem eigenen Vektorlayer `/layers/munichways`:
  - `frontend/load_munichways.mjs` liest das Geofabrik-PBF und übernimmt nur
    Wege mit `class:bicycle`, als `color`.
  - `frontend/Dockerfile` baut daraus mit tippecanoe Kacheln bis Zoom 19,
    unkomprimiert.
- `routing/cycling_attributes.lua` und `backend/src/cycling_attributes.py`
  lesen Oberfläche, Ebenheit und Breite von Radwegen je Straßenseite aus. Die
  Gesamtbreite der Fahrbahn gilt dabei bewusst nicht als Radwegbreite.
- `routing/bike.lua` gewichtet Wege nach `class:bicycle` und
  `cycleway:*=separate`.

## Universalformel

Aus dem Sheet:

```text
wenn highway_id > 0 (kein Kfz = 2, wenig Kfz = 1):
    Wert = highway_id + smoothness_id
sonst (viel Kfz = -1):
    Wert = highway_id + bicycle_id + width_id
Excel: =RUNDEN(...)  →  2 grün, 1 gelb, -1 rot, -2 schwarz
```

- `smoothness_id`: −1,5 bei schlechter Ebenheit oder schlechtem Belag,
  sonst 0.
- `bicycle_id`: −1, wenn es keine Radinfrastruktur gibt oder nur einen
  Schutzstreifen, sonst 0.
- `width_id`: +1,5, wenn der Radweg breiter als 2,20 m ist.
- Excel rundet ±0,5 von null weg. Der Wert 0 kommt daher nie vor.
- `class:bicycle` wird so übersetzt: −3/−2 schwarz, −1 rot, 1 gelb,
  2/3 grün (wie in `load_munichways.mjs`).

### Regeln für Stufe 2 (mit den Entscheidungen)

| Teil | Regel |
| --- | --- |
| Ausschluss (ohne Farbe) | `bicycle=no`, motorway, trunk, `bicycle=dismount`, `access=no/private` ohne Radfreigabe, `smoothness=impassable`, Treppen |
| kein Kfz (2) | cycleway, track, path; footway/pedestrian nur mit Radfreigabe |
| wenig Kfz (1) | residential, unclassified, living_street, service (ohne driveway/parking_aisle). Fahrradstraße wie ihre Straßenart; mit erkennbaren Kfz-Sperren wie „kein Kfz“ |
| viel Kfz (−1) | primary, secondary, tertiary samt `_link` |
| Begleitweg | Radweg neben einer Hauptstraße: Zweig „viel Kfz“ mit `bicycle_id` 0 und der Breite des Wegs. Wie solche Wege erkannt werden (`is_sidepath`, `footway=sidewalk`, Abstand), ist zu prüfen |
| Fahrbahn mit Begleitweg | `cycleway:both=separate`, beide Seiten `separate` oder `bicycle=use_sidepath`: ohne Farbe |
| `smoothness_id` −1,5 | `smoothness` intermediate oder schlechter. Ohne `smoothness`: sett, cobblestone, unhewn_cobblestone und unbefestigte Beläge außer compacted (gravel, dirt/earth, ground, grass, sand, mud, pebblestone, woodchips, rock) |
| `smoothness_id` 0 | asphalt, paved, chipseal, concrete, paving_stones, concrete:plates, compacted; fehlende Oberfläche |
| `bicycle_id` −1 | Keine Radinfrastruktur: keine `cycleway*`-Angabe, `no`/`none`, `shared_lane`, Schutzstreifen (`cycleway[:Seite]=lane` mit `cycleway[:Seite]:lane=advisory`) |
| `bicycle_id` 0 | Radfahrstreifen (`lane`, nicht advisory), `track` oder der Begleitweg selbst |
| `width_id` +1,5 | Breite des Radwegs (`cycleway[:Seite]:width` oder `width` des Begleitwegs) > 2,20 m, nie die Fahrbahnbreite |
| Seiten | Je Seite rechnen, die schlechtere zählt |

Die Beispiele aus dem Sheet ergeben mit diesen Regeln:

| Beispiel | Rechnung | Ergebnis |
| --- | --- | --- |
| Radl-Stammstrecke, cycleway, excellent | 2 + 0 | grün |
| Schotterweg, cycleway, intermediate | 2 − 1,5 = 0,5 | gelb |
| Anwohnerstraße, Asphalt | 1 + 0 | gelb |
| Anwohnerstraße, unebenes Pflaster (intermediate) | 1 − 1,5 = −0,5 | rot |
| Arnulfstraße, schmaler Begleitweg | −1 + 0 + 0 | rot |
| Blumenstraße, Begleitweg 2,8 m | −1 + 0 + 1,5 = 0,5 | gelb |
| Orleansstraße, kein Radweg | −1 − 1 + 0 | schwarz |
| Schleißheimer Straße, Schutzstreifen | −1 − 1 + 0 | schwarz |

Ampeln, Kreuzungen und Linksabbiegen aus dem Sheet sind Themen des Routings,
nicht der Linienfarbe. Sie gehören weder zu Stufe 1 noch zu Stufe 2.

## Stufe 1 – App: Kartenansicht „Radkarte“

### Regeln auf OpenMapTiles-Daten

| Farbe | OpenMapTiles-Merkmale |
| --- | --- |
| grün | `path`/`cycleway`; `path` mit Untertyp path, footway oder pedestrian und `bicycle` = yes, designated oder permissive; `track` |
| gelb | `minor`, `service` (ohne driveway/parking_aisle); grün eingestufte Wege mit `surface=unpaved` |
| rot | primary, secondary, tertiary samt Rampen, auch mit `bicycle=use_sidepath` und außerhalb von Tunneln mit `bicycle=no`; gelb eingestufte Straßen mit `surface=unpaved` |
| ohne Farbe | motorway, trunk, `bicycle` = no (außer Hauptstraßen außerhalb von Tunneln) oder dismount, `access=no` ohne Radfreigabe, Treppen, Wege ohne Radfreigabe, einseitige Radwege (`oneway`, fast immer Begleitwege), Bus- und Baustraßen, Fähren |

Eine fehlende Oberfläche wertet nicht ab. Schwarz kommt in Stufe 1 nicht vor.

### Abweichungen von der vollen Formel

Erst Stufe 2 behebt diese Punkte:

- Wo `class:bicycle` vorhanden ist, kennt Stufe 1 den Wert nicht. Die Linien
  von „Weitere Strecken“ liegen darüber und bleiben maßgeblich.
- Zweiseitige Begleitwege an Hauptstraßen erscheinen grün statt wie die
  Hauptstraße; einseitige bleiben ohne Farbe.
- Radstreifen, Schutzstreifen und Radwegbreite sind nicht erkennbar. Alle
  Hauptstraßen sind rot.
- Kopfsteinpflaster ist nicht erkennbar. `compacted` wird mit allen
  unbefestigten Belägen abgewertet.
- Fahrradstraßen mit Kfz-Sperren sind nicht erkennbar und bleiben gelb.

### Vorschlag zur Umsetzung

- `MapBackground.cyclingRating`, Bezeichnung „Radkarte“ / „Cycling map“.
  Ältere App-Versionen lesen den unbekannten gespeicherten Wert als `standard`.
- Neue Stilfunktion analog `createAerialMapStyle`:
  - Sie geht von `createCyclingMapStyle` bzw. `createDarkMapStyle` aus.
  - Gelbtöne und Petrol-Hervorhebungen der Standardkarte werden neutralisiert,
    damit nur die Bewertung Farbe trägt.
  - Darüber kommen Bewertungslinien mit `case`-Ausdrücken über `class`,
    `subclass`, `bicycle`, `surface`, `service` und `access`.
  - Die Linien liegen unter `housenumber` und damit unter den Beschriftungen
    und App-Overlays.
- Dezent, und ohne dass zwei Farben auf einer Straße erscheinen: eine
  Mittellinie, die nicht breiter ist als die Randlinie der Netze (höchstens
  etwa 4–5 px). Dann verdeckt eine MunichWays-Linie die berechnete Farbe ganz.
  Rot wird zusätzlich gestrichelt, wegen Rot-Grün-Schwäche und wie bei den
  Netzen.
- Eigene, gedämpfte Farben für die Nachtansicht.
- Eine Zeile Legende unter den Kacheln im Fenster „Karten“.
- Eine dritte Kachel mit gezeichneter Vorschau. Sie muss bei großer Schrift
  und auf schmalen Geräten noch lesbar und bedienbar sein.
- Quellenangaben wie bei der Standardkarte. Weder neue Netzanfragen noch
  Änderungen am Start oder an den Netz-Overlays.

### Umgesetzt, mit Änderungen nach erster Sichtung (04.12.2026)

- Die Radkarte ersetzt die bisherige Standardkarte und ist Voreinstellung.
  Gespeichert `standard` (und jeder unbekannte Wert) wird `cyclingRating`.
- Neue Ansicht „OSM“: der mitgelieferte OSM-Liberty-Stil unverändert, ohne
  App-Anpassungen, gleiche Quelle (OpenFreeMap). Ein OSM-Carto-Rasterlayer
  (tile.openstreetmap.org) wurde wegen der Nutzungsregeln der OSMF-Server
  nicht gewählt.
- Zoomstaffelung aus Radperspektive, je eine Zoomstufe: Beim Herauszoomen
  verschwindet zuerst Rot (ab z14 sichtbar), dann Gelb (ab z13), Grün bleibt
  am längsten. Die grauen Straßen der Grundkarte bleiben zur Orientierung.
- Grenze: Die OpenFreeMap-Kacheln enthalten Nebenstraßen ab z12, Radwege
  nennenswert erst ab z13 (z12 nur wenige Routen). Eine Radübersicht bei
  kleinem Zoom liefern nur die MunichWays-Netze oder die Kacheln aus Stufe 2.
- Begleitwege an Hauptstraßen (Handytest 04.12.2026): Ein Radweg macht eine
  Kfz-Hauptstraße nicht weniger stressig. Symbolisch trägt die Straße die
  Farbe: einseitige Radwege (`oneway`) bleiben ohne Farbe, Hauptstraßen mit
  `bicycle=use_sidepath` werden rot. Kachelauswertung Innenstadt (5×5 Kacheln
  z14): einseitige Radwege liegen zu 99 % an einer Straße, zu 85–91 % an einer
  Hauptstraße; zweiseitige nur zu 3–30 %. Zweiseitige Begleitwege, vor allem
  außerorts, bleiben in Stufe 1 grün. Radwege an Trunk-Straßen (Teile des
  Mittleren Rings) verlieren ihr Grün, die Straße bleibt grau.
  Hauptstraßen mit `bicycle=no` haben in München zu 92 % einen einseitigen
  Radweg daneben und werden außerhalb von Tunneln ebenfalls rot. Dunkelgrau
  für Hauptstraßen ohne `use_sidepath` wurde verworfen: 49 % davon haben in
  München einen einseitigen Radweg daneben, Radstreifen fehlen in den Kacheln.
- Kartenauswahl: drei Ansichten untereinander, kleine Vorschau links, damit
  die Bezeichnungen nicht umbrechen.
- Bewertungslinien liegen unter `building` (nicht unter `housenumber`), damit
  Gebäude und Beschriftungen sie überdecken.

### Risiken und Gegenmaßnahmen

| Risiko | Gegenmaßnahme |
| --- | --- |
| Kritische Pfade (Start, Offline, Navigation) | Es gibt nur eine weitere Stilvariante, gleiche Quellen, keine neue Ladelogik. Wechsel und Neuaufbau laufen über den vorhandenen Weg von Luftbild und Theme. |
| Die Route geht in den Farben unter | Die Route ist 10–14 px breit, die Bewertungslinien höchstens 4–5 px. Im Handytest während der Navigation prüfen. |
| Zwei Farben auf einer Straße | Die Bewertungslinien bleiben schmaler als die Netzlinien. Im Handytest prüfen. |
| Grobe Einstufung wird missverstanden | Die Legende weist auf die automatische Einstufung hin, MunichWays-Bewertungen haben Vorrang. |
| Leistung | Nur Linien-Layer auf der vorhandenen Vektorquelle, keine GeoJSON-Daten. |

### Automatische Prüfungen (geplant)

- Stilerzeugung, hell und dunkel: Layer vorhanden, unter `housenumber`,
  Filter und Farben wie in der Tabelle, Standardkarte unverändert.
- Einstellungen: Speichern und Laden der neuen Ansicht, unbekannter Wert und
  `standard` werden `cyclingRating`.
- Fenster „Karten“: drei Kacheln, Auswahl, Sperre während der Navigation,
  große Schrift.

## Stufe 2 – RadlNavi: Bewertungskacheln für Bayern

Siehe [munichways-radlnavi#57](https://github.com/MunichWays/munichways-radlnavi/issues/57)
und das [gemeinsame Analyse-Doc](https://claude.ai/artifact/UZuvRFPWkg5NvBfHU4XzDF).

### Entscheidungen vom 05.12.2026

| Frage | Entscheidung |
| --- | --- |
| Welche Linie trägt bei Hauptstraßen mit Radweg die Farbe? | Stufe 2: der Begleitweg, in der Bewertung der Hauptstraße; die Fahrbahn bleibt ohne Farbe. Stufe 1 bleibt unverändert, weil sie Begleitwege nicht sicher erkennt. |
| Wo entsteht der Layer? | Im RadlNavi-Repo, im selben Wochenbuild und auf demselben OSM-Stand wie das Routing. Ein eigenes Kartenrepo erst bei gemeinsamem Stil, Glyphen, Sprites oder Offline-Paketen. |
| Nutzt `bike.lua` die Formel für Wege ohne `class:bicycle`? | Ja, wenn der Vergleichsbericht plausibel ist, die Routing-Regressionstests laufen und Vergleichstests mit und ohne `class:bicycle` in München abgenommen sind. Dafür braucht RadlNavi ein Testprofil, das `class:bicycle` ignoriert. |
| Hosting der Kacheln | Statische Datei außerhalb des nginx-Frontends von RadlNavi; Anbieter nach Traffic. |
| Region | Bayern. Erweitern erst, wenn Partnerstädte außerhalb dazukommen und die Formel dort geprüft ist. |
| Offline | Nachrangig. Optional Stadt- oder Tourgebiete mit `maplibre_gl` vorab laden. |
| OSM-ID in den Kacheln | Ja, wenn die Dateigröße machbar ist, sonst zunächst nein. |
| RadlNavi-Web | Mittelfristig MapLibre GL JS mit demselben Stil wie die App. |
| Aktualisierung und Pflege | Wöchentlich mit dem Routing. Die Formel bekommt eine Version, das Sheet bleibt fachliche Vorlage, die Beispieltabelle die Abnahme. |

### Schnittstelle zur App

- Eine Datei `munichways-rating-bayern.pmtiles`, Ebene `rating`, Zoom 10 bis
  14. MapLibre vergrößert darüber selbst. `maplibre_gl` 0.28.1 unterstützt
  PMTiles-Quellen auf Android und iOS.
- Je Weg `r` (−2 bis 2) und `src` (MunichWays oder Formel), dazu die OSM-ID,
  wenn die Dateigröße das zulässt.
- Versionierte URL je Build plus eine feste URL auf den aktuellen Stand.
- `region.json` beschreibt, wo die Kacheln gelten. Dort blendet die Radkarte
  die Linien aus Stufe 1 aus, außerhalb bleiben sie. Ob das mit dem
  MapLibre-Ausdruck `within` performant geht, ist zu prüfen.
- Fehlen die Kacheln oder ist der Server nicht erreichbar, gelten weiter die
  Regeln aus Stufe 1.
- RadlNavi zeigt dieselbe Ebene statt `/layers/munichways`, die heute nur
  `class:bicycle` enthält und bis Zoom 19 unkomprimiert gebaut wird.

### Datenlage in Oberbayern

Eigene Auswertung des Geofabrik-Extrakts Oberbayern vom 05.12.2026 mit
pyosmium und einer vereinfachten Formel:

- `class:bicycle` deckt 3 % der bewerteten Weg-km ab; 97 % der Farben kämen
  aus der Formel.
- Rund 97 % der eingefärbten Hauptstraßen-km würden schwarz, weil Radwege
  meist als eigene Wege ohne Verweis an der Straße erfasst sind.
- `is_sidepath` und `footway=sidewalk` stehen an weniger als 1 % der Rad-,
  Fuß- und Feldwege. Begleitwege sind praktisch nur über den Abstand zur
  Hauptstraße erkennbar.
- `cycleway*:width` an Hauptstraßen: unter 0,1 %. Der Breitenbonus greift
  über die Straße fast nie.

### Reihenfolge

1. RadlNavi: Regelmodul in Lua, Vergleichsbericht Formel gegen
   `class:bicycle`, Testprofil ohne `class:bicycle` für München.
2. RadlNavi: Bewertungskacheln für Bayern im Wochenbuild, statisch gehostet.
3. App: Overlay in der Radkarte, eigenes Release nach #315.
4. Ausbau: `bike.lua` nutzt die Regel nach Abnahme in München; „Weitere
   Strecken“ als Kacheln; optional Offline-Gebiete.

## Später, nicht im Umfang

- Die 9,7 MB große Datei für „Weitere Strecken“ durch diese Kacheln ersetzen:
  schnellerer Start, weniger Speicher. Antippen für Details bräuchte dann eine
  ID je Weg.
- Getrennte Darstellung je Straßenseite (`line-offset`).
- Ampeln, Kreuzungen und Linksabbiegen bewerten.

## Offene Detailfragen

- Genaue Farbtöne, Linienbreiten und Zoomstufen festlegen; im Handytest
  abstimmen.
- Wie Begleitwege geometrisch erkannt werden (Stufe 2): `is_sidepath` und
  `footway=sidewalk` sind in Oberbayern zu selten (unter 1 %).
- `smoothness` very_bad oder horrible stärker abwerten?
- `fine_gravel`, `grass_paver`, `concrete:lanes`, `cobblestone:flattened` und
  `share_busway` einordnen.
- `highway=path` ohne Radangabe: in Deutschland ist Radfahren dort
  grundsätzlich erlaubt, im Gebirge ist es aber oft ein Wanderweg. Stufe 1
  färbt solche Wege nicht ein.
