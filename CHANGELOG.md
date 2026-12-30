# Changelog

## 3.3.1+110 - December 2026
* Android: open an address from other apps, such as Contacts or Calendar, in MunichWays. The route is shown; navigation starts by a tap, and a running navigation is replaced only after confirmation (#337).
* Address search also finds favourites, recent destinations and saved routes, by typing or voice and offline (#336); clear message when the search is unavailable; updated Munich street directory for typo correction (#339).
* Voice guidance: tight rounded curves (#332), the first turn right after the start (#338), and complete announcements when a large junction follows a turn.
* Map hints appear again: route link that cannot be opened, intermediate stop added, moving start or destination.
* Cycling map: rating lines in Bavaria no longer disappear after a map update; crossings of roads and railways are yellow instead of green (#340).

## 3.3.1+109 - December 2026
* iOS: fixed the crash on launch with apps built for iOS 27 by adopting the scene lifecycle; opening GPX files with "Open in MunichWays" moved along with it (#329).

## 3.3.1+108 - December 2026
* Worldwide cycling map described by what it shows: colours by type of way (cycle paths, residential streets, main roads) instead of "rough estimate", in the way details, the map menu and the comfort index (#327).

## 3.3.0+107 - December 2026
Highlight: the new worldwide cycling map ("Radkarte").
* Every street and path rated green, yellow, red or black. In Bavaria rated weekly from OpenStreetMap with the OSM rating level (`class:bicycle`) or the MunichWays formula, elsewhere roughly by street type (#315, #320).
* Details for every rated way: why it has its colour, route here, link to the way in OpenStreetMap; the formula page opens inside the app, in German or English (#324).
* Routing across all of Bavaria; the comfort index also uses the formula ratings, with a rough estimate for BRouter routes (#321).
* Automatic appearance follows sunrise and sunset only (#324).
* Stability: warning on poor GPS accuracy, missed turns, fine-tuned announcements.

## 3.2.3+98 - 2026-11-23
* Clear announcements and hints at large junctions (#305), announcements after tunnels, faster rerouting.
* Route mode "Entdeckertour" (#299) and hidden gems on the map (#268).
* Aerial view and more map views (#281); hints at the top of the screen (#290).

## 3.2.0 - 3.2.1+87 - October 2026
* Import routes from RadlNavi and komoot by link or QR code: plan on the PC, ride with the app (#168, #265); GPX import with up to 50 stops (#288).
* Better voice guidance: start announcements, street names, U-turn after leaving the route (#262, #273, #278).
* Light 3D view while navigating (#276) and arrival time (#275).
* Tips on first start, welcome and safety notice, favourite places (#144, #209, #217).

## 3.1.14 - 3.1.23+71 - August to October 2026
* Routing with the new MunichWays RadlNavi, BRouter as fallback with announcements (#200-#204, #233).
* Automatic rerouting, pause, more precise announcements (#171, #235, #240).
* Comfort index for routes (#211), energy saving mode (#212), dark mode at night (#191).
* Move start and destination on the map, routes with stops (#181); voice guidance in the background on iOS (#242).

## 3.1.5 - 3.1.13+52 - July to August 2026
* Voice guidance, also with the phone in standby; worldwide routing with BRouter.
* Routes with another start and stops, saved destinations, improved place search.
* Bundled cycling network as fallback, faster Android map start, better accessibility.

## 3.0.0+31
* Migrated the map stack from `flutter_map` to MapLibre and removed legacy map code paths.
* Introduced a new map overlay layout with modal sheets for info, settings, bike network selection, place search, and street details.
* Added map controls customization (button visibility/settings) and improved on-map navigation UX, including loading and off-screen destination handling.
* Switched to a customized OpenFreeMap Positron style and improved map readability (label halo, line layering, zoom-aware route widths).

##  2.0.2+27
* Version fix

##  2.0.2+26
* Show all at start

##  2.0.1+25
* map rotation

##  2.0.0+24
* routing by RadlNeva.de
  
##  1.2.2+23
* Fix Crash on zooming out map
* Set Android Target SDK to API 33

##  1.2.1+21
* Version fix

##  1.2.1+20
* Switch to Mapillary API v4. Mapillary images are displayed again.

##  1.2.0+19
* Direction arrow to the destination is displayed in the edge of the screen.

## 1.1.2+18 - in Progress

## 1.1.1+17
* Update munichways.com url to munichways.de url

## 1.1.0+16
* Add custom text for first search #52
* Add Gesamtznetz quick toggle #55
* Adjust display of lines on map to improve visibility #44
* Move delete radlnetz to settings #56
* Fix Trigger search action over keyboard #53
* Fix zoom/rotation of OSMCreditsWidget
* flutter_map update to improve performance
* flutter update to 2.10.0

## 1.0.1+14
* Keep screen awake while destination locating is active
* Allow to display App when screen is locked on Android

## 1.0.0+13
* Fix Radlvorrang description

## 0.0.10+12
* Add Location Search
* Update flutter to 2.2.1

## 0.0.9+11
* Adjust to geojson changes
* Add caching to improve data consumption
* Fix asking repeatedly for enable location services on Android

## 0.0.8+10
* Upgrade to flutter 1.22.4
* Fix route color
* Fix iOS App icon
* Migrate to Radl-Vorrangnetz V03
* Update StreetDetails
* Update Bikenetselection
* Add Mapillary Image to Streetdetails

## 0.0.7+9
* Update Logo
* Move map along current position
* Remove refresh button on map
* Update API to gesamtnetz_V02.geojson

## 0.0.6+8
* Fix missing internet permission on android

## 0.0.5+7
* Use flutter_maps with OpenStreetMap

## 0.0.4+6
* Bugfix: Hide grey (planned) routes
