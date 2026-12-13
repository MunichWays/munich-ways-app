import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:munich_ways/model/route.dart';
import 'package:munich_ways/ui/map/map_overlay/map_route_comfort_summary.dart';

RouteComfort _comfort({required bool estimated, int? index = 74}) =>
    RouteComfort(
      index: index,
      coverage: index == null ? 55 : 92,
      sufficientCoverage: index != null,
      estimated: estimated,
      distribution: const RouteComfortDistribution(
          black: 0, red: 20, yellow: 30, green: 42, unrated: 8),
    );

Future<void> _pump(WidgetTester tester, RouteComfort comfort) =>
    tester.pumpWidget(MaterialApp(
      home: Scaffold(body: MapRouteComfortCard(comfort: comfort)),
    ));

void main() {
  testWidgets('a coarse BRouter index says it rates by type of way',
      (tester) async {
    await _pump(tester, _comfort(estimated: true));
    expect(find.text('74/100'), findsOneWidget);
    expect(find.text('nach Art der Wege'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('comfort-estimated-hint')), findsOneWidget);
  });

  testWidgets('without index the coverage comes first', (tester) async {
    await _pump(tester, _comfort(estimated: true, index: null));
    expect(find.text('55 % bewertet · nach Art der Wege'), findsOneWidget);
  });

  testWidgets('the RadlNavi index shows no estimate hint', (tester) async {
    await _pump(tester, _comfort(estimated: false));
    expect(find.textContaining('nach Art der Wege'), findsNothing);

    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('comfort-estimated-hint')), findsNothing);
  });
}
