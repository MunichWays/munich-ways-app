Source: Landeshauptstadt München, GeodatenService München

Dataset: "Münchner Adressen"
https://opendata.muenchen.de/dataset/adressen_opendata

Resource:
https://karten.muenchen.de/resources/gsm/__docs/adressen_aktuell.txt

License: Datenlizenz Deutschland – Namensnennung – Version 2.0
https://www.govdata.de/dl-de/by-2-0

`munich_streets.txt` contains the unique `STRANAM` values extracted from the
official address dataset. The source dataset is updated weekly.

Check and apply changes (new, removed or renamed streets) with
`dart run tool/update_munich_streets.dart` (shows them) and
`dart run tool/update_munich_streets.dart --write` (updates the list).
RadlNavi uses the same list (`frontend/public/search/munich_streets.txt`).
Last update: 2026-12-30 (new: Am Freihamer Park, Margot-Linsert-Str.;
removed: Heckenstallertunnel).
