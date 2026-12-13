import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:munich_ways/localization/app_localizations.dart';
import 'package:munich_ways/model/rated_way.dart';
import 'package:munich_ways/ui/map/cycling_rating_map_style.dart';
import 'package:munich_ways/ui/street_details/rated_way_details_sheet.dart';

Widget _app(RatedWay way, {VoidCallback? onRouteHere}) => MaterialApp(
      locale: const Locale('de'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: RatedWayDetailsSheet(way: way, onRouteHere: onRouteHere),
        ),
      ),
    );

void main() {
  test('the dot has the colour of the line on the Radkarte', () {
    expect(cyclingRatingColorValue(2, dark: false), 0xFF298A63);
    expect(cyclingRatingColorValue(1, dark: false), 0xFFE6B800);
    expect(cyclingRatingColorValue(-1, dark: true), 0xFFFF6659);
    expect(cyclingRatingColorValue(-2, dark: true), 0xFFB0B0B0);
  });

  testWidgets('a formula way in Bavaria: colour, reason, formula and OSM',
      (tester) async {
    var routed = 0;
    await tester.pumpWidget(_app(
      const RatedWay(
        rating: 1,
        source: RatedWaySource.formula,
        reason: 'residential 1 | smoothness=good +0',
        osmId: 4438181,
      ),
      onRouteHere: () => routed++,
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Route hierhin'));
    expect(routed, 1);

    expect(find.text('Gelb · MunichWays Formel'), findsOneWidget);
    expect(find.text('Warum diese Farbe?'), findsOneWidget);
    expect(find.text('Ausgangswert: Wohnstraße – Gelb'), findsOneWidget);
    expect(find.text('Ebenheit: gut → keine Änderung'), findsOneWidget);
    expect(find.text('So rechnet die MunichWays Formel'), findsOneWidget);
    expect(find.text('Weg 4438181 in OpenStreetMap ansehen'), findsOneWidget);
    expect(find.textContaining('wöchentlichen Aktualisierung'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('outside Bavaria: rating by type of way, no OSM link',
      (tester) async {
    await tester.pumpWidget(_app(const RatedWay(
      rating: -1,
      source: RatedWaySource.coarse,
      streetClass: 'secondary',
    )));
    await tester.pumpAndSettle();

    expect(find.text('Rot · nach Art des Wegs'), findsOneWidget);
    expect(find.textContaining('Ausgangswert: Haupt- oder Durchgangsstraße'),
        findsOneWidget);
    expect(
        find.text('So färbt die Radkarte nach Art des Wegs'), findsOneWidget);
    expect(find.textContaining('OpenStreetMap ansehen'), findsNothing);
    expect(
        find.textContaining('nach seiner Art und Oberfläche'), findsOneWidget);
  });

  testWidgets('tiles without a reason still show colour and links',
      (tester) async {
    await tester.pumpWidget(_app(const RatedWay(
      rating: 2,
      source: RatedWaySource.osmRatingLevel,
      osmId: 7,
    )));
    await tester.pumpAndSettle();

    expect(find.text('Grün · OSM-Bewertungs-Level'), findsOneWidget);
    expect(find.text('Warum diese Farbe?'), findsNothing);
    expect(find.text('Was ist das OSM-Bewertungs-Level?'), findsOneWidget);
    expect(find.text('Weg 7 in OpenStreetMap ansehen'), findsOneWidget);
  });
}
